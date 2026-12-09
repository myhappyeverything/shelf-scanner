import SwiftUI
import ARKit
import RealityKit
import Vision

/// One piece of text Vision recognized this frame, for the diagnostics panel.
struct ScannedText: Identifiable {
    let id = UUID()
    let transcript: String
    let matched: Bool
}

/// A quadrilateral in the AR view's coordinate space (points).
struct Quad {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint
}

/// A recognized-text box to draw over the live camera feed.
struct OverlayBox: Identifiable {
    let id = UUID()
    var quad: Quad
    var matched: Bool
}

/// Where to draw the remembered "found book" indicator: a ring when the anchor
/// is on screen, an edge arrow pointing back to it when it's off screen.
struct FoundMarker {
    var onScreen: Bool
    var point: CGPoint
    var angleRadians: Double
    var distanceMeters: Float
}

/// ARKit-backed scanner. For now it is a verification build: it runs our own
/// Vision OCR on the camera frames and draws the actual recognized-text boxes on
/// screen so we can confirm the coordinate mapping before re-adding the
/// world-anchored "arrow back to the book" feature.
struct ARScannerView: UIViewRepresentable {
    var targetTokens: [String]
    @Binding var recognized: [ScannedText]
    @Binding var boxes: [OverlayBox]
    @Binding var confirmed: Bool
    @Binding var marker: FoundMarker?
    @Binding var trackingStatus: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero, cameraMode: .ar,
                            automaticallyConfigureSession: false)
        context.coordinator.arView = arView
        arView.session.delegate = context.coordinator

        let config = ARWorldTrackingConfiguration()
        if let fmt = ARWorldTrackingConfiguration
            .recommendedVideoFormatForHighResolutionFrameCapturing {
            config.videoFormat = fmt
        }
        arView.session.run(config)
        return arView
    }

    func updateUIView(_ arView: ARView, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ arView: ARView, coordinator: Coordinator) {
        arView.session.pause()
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, ARSessionDelegate {
        var parent: ARScannerView
        weak var arView: ARView?

        private var frameTick: UInt64 = 0
        private var ocrBusy = false
        private let ocrQueue = DispatchQueue(label: "shelfscanner.ocr", qos: .userInitiated)

        /// Match must persist for this many OCR cycles before we call it found.
        private let confirmThreshold = 2
        private var confirmCount = 0

        /// Remembered world position of the found book, anchored once and frozen.
        private var foundWorldPos: SIMD3<Float>?
        private var lastTokens: [String] = []

        init(_ parent: ARScannerView) { self.parent = parent }

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            // New search target => forget the previous anchor.
            if parent.targetTokens != lastTokens {
                lastTokens = parent.targetTokens
                foundWorldPos = nil
                confirmCount = 0
            }

            // Cheap: reproject the frozen anchor every frame for the arrow/ring.
            updateMarker(frame: frame)

            frameTick &+= 1
            guard frameTick % 8 == 0, !ocrBusy,
                  !parent.targetTokens.isEmpty else { return }
            guard let viewSize = arView?.bounds.size, viewSize != .zero else { return }

            ocrBusy = true
            let buffer = frame.capturedImage
            ocrQueue.async { [weak self] in
                self?.runOCR(buffer, viewSize: viewSize)
            }
        }

        func session(_ session: ARSession,
                     cameraDidChangeTrackingState camera: ARCamera) {
            let text: String
            switch camera.trackingState {
            case .normal: text = "normal"
            case .notAvailable: text = "unavailable"
            case .limited(.excessiveMotion): text = "limited (slow down)"
            case .limited(.insufficientFeatures): text = "limited (low detail)"
            case .limited(.initializing): text = "initializing…"
            case .limited(.relocalizing): text = "relocalizing…"
            case .limited: text = "limited"
            @unknown default: text = "—"
            }
            DispatchQueue.main.async { self.parent.trackingStatus = text }
        }

        // MARK: OCR

        private func runOCR(_ buffer: CVPixelBuffer, viewSize: CGSize) {
            defer { ocrBusy = false }
            let tokens = parent.targetTokens

            // Native captured image is landscape; passing .right to Vision makes
            // it upright portrait, so the upright image dimensions are swapped.
            let uprightW = CGFloat(CVPixelBufferGetHeight(buffer))
            let uprightH = CGFloat(CVPixelBufferGetWidth(buffer))

            let upright = recognize(buffer, orientation: .right)
            let rotated = recognize(buffer, orientation: .up)

            var scanned: [ScannedText] = []
            var overlay: [OverlayBox] = []
            var matchedThisCycle = false
            var matchedCenter: CGPoint?

            // Upright pass: draw boxes (mapping we want to verify) + match.
            for (text, box) in upright {
                let matched = FuzzyMatcher.isMatch(recognizedText: text, tokens: tokens)
                scanned.append(ScannedText(transcript: text, matched: matched))
                let quad = viewQuad(for: box, imageW: uprightW, imageH: uprightH,
                                    size: viewSize)
                overlay.append(OverlayBox(quad: quad, matched: matched))
                if matched {
                    matchedThisCycle = true
                    if matchedCenter == nil {
                        matchedCenter = CGPoint(
                            x: (quad.topLeft.x + quad.bottomRight.x) / 2,
                            y: (quad.topLeft.y + quad.bottomRight.y) / 2)
                    }
                }
            }
            // Rotated pass: transcripts only (spine text), no box mapping yet.
            for (text, _) in rotated {
                let matched = FuzzyMatcher.isMatch(recognizedText: text, tokens: tokens)
                scanned.append(ScannedText(transcript: "↻ " + text, matched: matched))
                if matched { matchedThisCycle = true }
            }

            if matchedThisCycle {
                confirmCount = min(confirmCount + 1, confirmThreshold + 2)
            } else {
                confirmCount = max(confirmCount - 1, 0)
            }
            let isConfirmed = confirmCount >= confirmThreshold

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.parent.recognized = scanned
                self.parent.boxes = overlay
                self.parent.confirmed = isConfirmed
                // Anchor the found book once, when confirmed, then freeze it.
                if isConfirmed, self.foundWorldPos == nil,
                   let center = matchedCenter,
                   let world = self.raycastWorld(from: center) {
                    self.foundWorldPos = world
                }
            }
        }

        private func recognize(_ buffer: CVPixelBuffer,
                               orientation: CGImagePropertyOrientation)
        -> [(String, CGRect)] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.012
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer,
                                                orientation: orientation, options: [:])
            try? handler.perform([request])
            guard let results = request.results else { return [] }
            return results.compactMap { obs in
                guard let top = obs.topCandidates(1).first else { return nil }
                return (top.string, obs.boundingBox)
            }
        }

        /// Map a Vision box (normalized, bottom-left origin, in the upright
        /// portrait image) to AR-view points. ARView shows the camera with
        /// aspect-fill (scale to cover, crop overflow, centered), so we replicate
        /// that exactly instead of relying on displayTransform's orientation.
        private func viewQuad(for box: CGRect, imageW: CGFloat, imageH: CGFloat,
                              size: CGSize) -> Quad {
            let scale = max(size.width / imageW, size.height / imageH)
            let scaledW = imageW * scale, scaledH = imageH * scale
            let offsetX = (size.width - scaledW) / 2
            let offsetY = (size.height - scaledH) / 2
            func pt(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
                // nx/ny are normalized, bottom-left origin. Flip y to top-left.
                let px = nx * imageW
                let py = (1 - ny) * imageH
                return CGPoint(x: px * scale + offsetX, y: py * scale + offsetY)
            }
            return Quad(topLeft: pt(box.minX, box.maxY),
                        topRight: pt(box.maxX, box.maxY),
                        bottomRight: pt(box.maxX, box.minY),
                        bottomLeft: pt(box.minX, box.minY))
        }

        // MARK: Anchoring + marker (runs on the main thread)

        private func raycastWorld(from point: CGPoint) -> SIMD3<Float>? {
            guard let arView else { return nil }
            if let hit = arView.raycast(from: point, allowing: .estimatedPlane,
                                        alignment: .any).first {
                return simd_make_float3(hit.worldTransform.columns.3)
            }
            // No plane hit — place along the camera ray so the bearing is right.
            if let ray = arView.ray(through: point) {
                return ray.origin + ray.direction * 0.6
            }
            return nil
        }

        private func updateMarker(frame: ARFrame) {
            guard let arView, let world = foundWorldPos else {
                if parent.marker != nil { parent.marker = nil }
                return
            }
            let size = arView.bounds.size
            guard size != .zero else { return }

            let camTransform = frame.camera.transform
            let camPos = simd_make_float3(camTransform.columns.3)
            let distance = simd_distance(camPos, world)
            let inCam = camTransform.inverse * SIMD4<Float>(world, 1)
            let inFront = inCam.z < 0
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let bounds = CGRect(origin: .zero, size: size)
            let projected = arView.project(world)

            if inFront, let s = projected, bounds.contains(s) {
                parent.marker = FoundMarker(onScreen: true, point: s,
                                            angleRadians: 0, distanceMeters: distance)
                return
            }
            var dir: CGVector
            if inFront, let s = projected {
                dir = CGVector(dx: s.x - center.x, dy: s.y - center.y)
            } else {
                dir = CGVector(dx: CGFloat(inCam.x), dy: CGFloat(-inCam.y))
            }
            if abs(dir.dx) < 0.0001 && abs(dir.dy) < 0.0001 { dir = CGVector(dx: 0, dy: 1) }
            let edge = edgePoint(center: center, dir: dir, size: size, inset: 46)
            parent.marker = FoundMarker(onScreen: false, point: edge,
                                        angleRadians: Double(atan2(dir.dy, dir.dx)),
                                        distanceMeters: distance)
        }

        private func edgePoint(center: CGPoint, dir: CGVector,
                               size: CGSize, inset: CGFloat) -> CGPoint {
            let hw = size.width / 2 - inset
            let hh = size.height / 2 - inset
            let len = max(hypot(dir.dx, dir.dy), 0.0001)
            let dx = dir.dx / len, dy = dir.dy / len
            let sx = dx == 0 ? CGFloat.greatestFiniteMagnitude : hw / abs(dx)
            let sy = dy == 0 ? CGFloat.greatestFiniteMagnitude : hh / abs(dy)
            let s = min(sx, sy)
            return CGPoint(x: center.x + dx * s, y: center.y + dy * s)
        }
    }
}

/// Draws the matched-book highlight. In `debug` mode it also outlines every
/// other recognized text box (cyan) for calibration.
struct BoxesOverlay: View {
    let boxes: [OverlayBox]
    var debug: Bool = false

    var body: some View {
        Canvas { context, _ in
            for b in boxes {
                var path = Path()
                path.move(to: b.quad.topLeft)
                path.addLine(to: b.quad.topRight)
                path.addLine(to: b.quad.bottomRight)
                path.addLine(to: b.quad.bottomLeft)
                path.closeSubpath()
                if b.matched {
                    context.fill(path, with: .color(Theme.success.opacity(0.22)))
                    context.stroke(path, with: .color(Theme.success), lineWidth: 3)
                } else if debug {
                    context.stroke(path, with: .color(.cyan.opacity(0.55)), lineWidth: 1.5)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The remembered-book indicator: a ring when the anchor is on screen, an edge
/// arrow pointing back to it (with distance) when it's off screen.
struct MarkerOverlay: View {
    let marker: FoundMarker?

    var body: some View {
        if let m = marker {
            if m.onScreen {
                Circle()
                    .stroke(Color.green, lineWidth: 4)
                    .frame(width: 96, height: 96)
                    .position(m.point)
                    .allowsHitTesting(false)
            } else {
                VStack(spacing: 2) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 36, weight: .bold))
                        .rotationEffect(.radians(m.angleRadians + .pi / 2))
                    Text(String(format: "%.1f m", m.distanceMeters))
                        .font(.caption2.bold())
                }
                .foregroundStyle(.green)
                .shadow(radius: 3)
                .position(m.point)
                .allowsHitTesting(false)
            }
        }
    }
}

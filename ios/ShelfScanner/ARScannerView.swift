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

/// Where to draw the "found book" indicator. When the anchored book is on
/// screen we draw a ring on it; when it's off screen we draw an arrow at the
/// edge pointing toward its remembered world position.
struct FoundMarker {
    var onScreen: Bool
    var point: CGPoint          // on-screen position, or edge point for the arrow
    var angleRadians: Double    // arrow heading (screen space, 0 = +x / right)
    var distanceMeters: Float
}

/// ARKit-backed scanner. A single ARSession gives us both the camera frames to
/// run our own Vision OCR on (better range than DataScanner) and world tracking
/// so a found book's position persists as the phone moves.
struct ARScannerView: UIViewRepresentable {
    var targetTokens: [String]
    @Binding var recognized: [ScannedText]
    @Binding var marker: FoundMarker?
    @Binding var matchFound: Bool
    @Binding var trackingStatus: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero, cameraMode: .ar,
                            automaticallyConfigureSession: false)
        context.coordinator.arView = arView
        arView.session.delegate = context.coordinator

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.vertical, .horizontal]
        // Higher-resolution frames => more pixels on distant spine text.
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

        /// Remembered world position of the found book (nil until found).
        private var foundWorldPos: SIMD3<Float>?

        init(_ parent: ARScannerView) { self.parent = parent }

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            // Cheap: reproject the remembered anchor to the screen every frame.
            updateMarker(frame: frame)

            // Expensive: throttle OCR to a few frames per second.
            frameTick &+= 1
            guard frameTick % 8 == 0, !ocrBusy,
                  !parent.targetTokens.isEmpty else { return }

            guard let viewSize = arView?.bounds.size, viewSize != .zero else { return }
            ocrBusy = true
            let buffer = frame.capturedImage
            let display = frame.displayTransform(for: .portrait, viewportSize: viewSize)
            ocrQueue.async { [weak self] in
                self?.runOCR(buffer, displayTransform: display, viewSize: viewSize)
            }
        }

        func session(_ session: ARSession,
                     cameraDidChangeTrackingState camera: ARCamera) {
            let text: String
            switch camera.trackingState {
            case .normal: text = "normal"
            case .notAvailable: text = "unavailable"
            case .limited(let reason):
                switch reason {
                case .excessiveMotion: text = "limited (slow down)"
                case .insufficientFeatures: text = "limited (low detail)"
                case .initializing: text = "initializing…"
                case .relocalizing: text = "relocalizing…"
                @unknown default: text = "limited"
                }
            @unknown default: text = "—"
            }
            DispatchQueue.main.async { self.parent.trackingStatus = text }
        }

        // MARK: OCR

        private func runOCR(_ buffer: CVPixelBuffer,
                            displayTransform: CGAffineTransform,
                            viewSize: CGSize) {
            defer { ocrBusy = false }
            let tokens = parent.targetTokens

            // Pass A — upright: boxes usable for anchoring.
            let upright = recognize(buffer, orientation: .right)
            // Pass B — rotated 90°: catches vertical spine text (transcripts only).
            let rotated = recognize(buffer, orientation: .up)

            var scanned: [ScannedText] = []
            var matchNormalizedCenter: CGPoint?   // Vision space, bottom-left origin

            for (text, box) in upright {
                let matched = FuzzyMatcher.isMatch(recognizedText: text, tokens: tokens)
                scanned.append(ScannedText(transcript: text, matched: matched))
                if matched, matchNormalizedCenter == nil {
                    matchNormalizedCenter = CGPoint(x: box.midX, y: box.midY)
                }
            }
            for (text, _) in rotated {
                let matched = FuzzyMatcher.isMatch(recognizedText: text, tokens: tokens)
                scanned.append(ScannedText(transcript: "↻ " + text, matched: matched))
                if matched, matchNormalizedCenter == nil {
                    matchNormalizedCenter = CGPoint(x: 0.5, y: 0.5) // position unknown; use center
                }
            }

            // Convert the matched text's normalized box to a view point.
            var viewPoint: CGPoint?
            if let c = matchNormalizedCenter {
                let topLeft = CGPoint(x: c.x, y: 1 - c.y).applying(displayTransform)
                viewPoint = CGPoint(x: topLeft.x * viewSize.width,
                                    y: topLeft.y * viewSize.height)
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.parent.recognized = scanned
                if let p = viewPoint, let world = self.raycastWorld(from: p) {
                    self.foundWorldPos = world
                }
                self.parent.matchFound = self.foundWorldPos != nil
            }
        }

        private func recognize(_ buffer: CVPixelBuffer,
                               orientation: CGImagePropertyOrientation)
        -> [(String, CGRect)] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.012   // read smaller / more distant text
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer,
                                                orientation: orientation, options: [:])
            try? handler.perform([request])
            guard let results = request.results else { return [] }
            return results.compactMap { obs in
                guard let top = obs.topCandidates(1).first else { return nil }
                return (top.string, obs.boundingBox)
            }
        }

        // MARK: Anchoring

        private func raycastWorld(from point: CGPoint) -> SIMD3<Float>? {
            guard let arView else { return nil }
            if let hit = arView.raycast(from: point, allowing: .estimatedPlane,
                                        alignment: .any).first {
                return simd_make_float3(hit.worldTransform.columns.3)
            }
            // No plane hit — place along the camera ray at a default distance so
            // the bearing (what the arrow needs) is still correct.
            if let ray = arView.ray(through: point) {
                return ray.origin + ray.direction * 0.6
            }
            return nil
        }

        // MARK: Marker projection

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

/// Draws the found-book indicator: a ring when on screen, an edge arrow when not.
struct MarkerOverlay: View {
    let marker: FoundMarker?

    var body: some View {
        if let m = marker {
            if m.onScreen {
                ZStack {
                    Circle()
                        .stroke(Color.green, lineWidth: 4)
                        .frame(width: 92, height: 92)
                    Text("Found")
                        .font(.caption.bold())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.green).foregroundStyle(.black)
                        .clipShape(Capsule())
                        .offset(y: 62)
                }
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

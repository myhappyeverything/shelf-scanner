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

/// ARKit-backed scanner. For now it is a verification build: it runs our own
/// Vision OCR on the camera frames and draws the actual recognized-text boxes on
/// screen so we can confirm the coordinate mapping before re-adding the
/// world-anchored "arrow back to the book" feature.
struct ARScannerView: UIViewRepresentable {
    var targetTokens: [String]
    @Binding var recognized: [ScannedText]
    @Binding var boxes: [OverlayBox]
    @Binding var confirmed: Bool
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

        init(_ parent: ARScannerView) { self.parent = parent }

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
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

            // Upright pass: draw boxes (mapping we want to verify) + match.
            for (text, box) in upright {
                let matched = FuzzyMatcher.isMatch(recognizedText: text, tokens: tokens)
                scanned.append(ScannedText(transcript: text, matched: matched))
                overlay.append(OverlayBox(quad: viewQuad(for: box,
                                                         imageW: uprightW,
                                                         imageH: uprightH,
                                                         size: viewSize),
                                          matched: matched))
                if matched { matchedThisCycle = true }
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
    }
}

/// Draws recognized-text boxes over the live feed: all text faint, matches green.
struct BoxesOverlay: View {
    let boxes: [OverlayBox]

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
                    context.fill(path, with: .color(.green.opacity(0.25)))
                    context.stroke(path, with: .color(.green), lineWidth: 3)
                } else {
                    context.stroke(path, with: .color(.cyan.opacity(0.6)), lineWidth: 1.5)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

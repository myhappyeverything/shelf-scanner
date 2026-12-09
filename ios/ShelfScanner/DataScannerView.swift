import SwiftUI
import VisionKit

/// A quadrilateral in the scanner view's coordinate space (points).
struct Quad: Identifiable {
    let id = UUID()
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint
}

/// One piece of text Vision recognized this frame, for the diagnostics panel.
struct ScannedText: Identifiable {
    let id = UUID()
    let transcript: String
    let matched: Bool
}

/// Wraps VisionKit's live text scanner. Apple's on-device OCR handles text
/// orientation (spines included), focus, and tracking for us — so all we do is
/// filter the recognized items for the target title and publish highlight quads.
struct DataScannerView: UIViewControllerRepresentable {
    var targetTokens: [String]
    @Binding var highlights: [Quad]
    @Binding var matchFound: Bool
    @Binding var recognized: [ScannedText]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .accurate,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: true,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: false,
            isHighlightingEnabled: false   // we draw our own highlights
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.parent = self
        try? scanner.startScanning()
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController,
                                          coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var parent: DataScannerView

        init(_ parent: DataScannerView) { self.parent = parent }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            refresh(allItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didUpdate updatedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            refresh(allItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didRemove removedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            refresh(allItems)
        }

        private func refresh(_ items: [RecognizedItem]) {
            let tokens = parent.targetTokens
            var quads: [Quad] = []
            var texts: [ScannedText] = []
            for item in items {
                guard case let .text(text) = item else { continue }
                let matched = FuzzyMatcher.isMatch(recognizedText: text.transcript,
                                                   tokens: tokens)
                texts.append(ScannedText(transcript: text.transcript, matched: matched))
                if matched {
                    let b = item.bounds
                    quads.append(Quad(topLeft: b.topLeft,
                                      topRight: b.topRight,
                                      bottomRight: b.bottomRight,
                                      bottomLeft: b.bottomLeft))
                }
            }
            DispatchQueue.main.async { [weak self] in
                self?.parent.highlights = quads
                self?.parent.matchFound = !quads.isEmpty
                self?.parent.recognized = texts
            }
        }
    }
}

/// Draws the matched-spine highlight quads over the live camera feed.
struct HighlightOverlay: View {
    let quads: [Quad]

    var body: some View {
        Canvas { context, _ in
            for q in quads {
                var path = Path()
                path.move(to: q.topLeft)
                path.addLine(to: q.topRight)
                path.addLine(to: q.bottomRight)
                path.addLine(to: q.bottomLeft)
                path.closeSubpath()
                context.fill(path, with: .color(.green.opacity(0.22)))
                context.stroke(path, with: .color(.green), lineWidth: 3)
            }
        }
        .allowsHitTesting(false)
    }
}

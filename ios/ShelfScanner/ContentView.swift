import SwiftUI
import ARKit

struct ContentView: View {
    @State private var title = ""
    @State private var scanning = false
    @State private var confirmed = false
    @State private var boxes: [OverlayBox] = []
    @State private var marker: FoundMarker?
    @State private var recognized: [ScannedText] = []
    @State private var trackingStatus = "—"
    @State private var showDiagnostics = true
    @FocusState private var titleFocused: Bool

    private var tokens: [String] { FuzzyMatcher.targetTokens(title) }

    private var scannerReady: Bool { ARWorldTrackingConfiguration.isSupported }

    private var canStart: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            scannerArea
            statusBar
        }
        .background(Color(.systemBackground))
    }

    // MARK: - Search bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Book title (and author, optional)", text: $title)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($titleFocused)
                .submitLabel(.search)
                .onSubmit { start() }
            Button(scanning ? "Stop" : "Scan") {
                scanning ? stop() : start()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!scanning && !canStart)
        }
        .padding(12)
    }

    // MARK: - Scanner area

    private var scannerArea: some View {
        ZStack {
            Color.black
            if scanning && scannerReady {
                ARScannerView(targetTokens: tokens,
                              recognized: $recognized,
                              boxes: $boxes,
                              confirmed: $confirmed,
                              marker: $marker,
                              trackingStatus: $trackingStatus)
                BoxesOverlay(boxes: boxes)
                MarkerOverlay(marker: marker)
                if confirmed {
                    Text("✓ Found on this shelf")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.green).foregroundStyle(.black)
                        .clipShape(Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: .top)
                        .padding(.top, 12)
                }
                if showDiagnostics {
                    diagnosticsPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: .bottom)
                }
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private var placeholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 54))
                .foregroundStyle(.secondary)
            Text(scannerReady
                 ? "Enter a title and tap Scan, then pan across the shelf."
                 : "This needs a real iPhone (ARKit + camera). Run on a device to try it.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 32)
        }
    }

    // MARK: - Diagnostics

    private var diagnosticsPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Matching: " + (tokens.isEmpty ? "—" : tokens.joined(separator: " · ")))
                .foregroundStyle(.white)
            Text("Tracking: \(trackingStatus)   ·   Recognized \(recognized.count) item(s):")
                .foregroundStyle(.white.opacity(0.65))
            if recognized.isEmpty {
                Text("None yet. ↻ marks text read in the rotated (spine) pass.")
                    .foregroundStyle(.yellow.opacity(0.9))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(recognized) { t in
                            Text((t.matched ? "✓ " : "• ") + t.transcript)
                                .foregroundStyle(t.matched ? .green : .white.opacity(0.85))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 150)
            }
        }
        .font(.caption2.monospaced())
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.6))
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(confirmed ? Color.green : Color.secondary)
            Spacer()
            if scanning {
                Button {
                    // TODO: capture a high-res frame and call CloudFallback.locate(...)
                } label: {
                    Label("Search harder", systemImage: "cloud")
                }
                .font(.subheadline)
                .disabled(!CloudFallback.isConfigured)
            }
            Button {
                showDiagnostics.toggle()
            } label: {
                Image(systemName: showDiagnostics ? "ladybug.fill" : "ladybug")
            }
            .font(.subheadline)
            .tint(showDiagnostics ? .green : .secondary)
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
    }

    private var statusColor: Color {
        if confirmed { return .green }
        return scanning ? .green.opacity(0.6) : .secondary
    }

    private var statusText: String {
        if !scanning { return "Enter a title to begin." }
        if let m = marker, !m.onScreen { return "Found it — follow the arrow back." }
        if confirmed { return "Found it — highlighted in green." }
        return "Scanning… pan slowly across the spines."
    }

    // MARK: - Actions

    private func start() {
        guard canStart else { return }
        titleFocused = false
        scanning = true
    }

    private func stop() {
        scanning = false
        boxes = []
        marker = nil
        recognized = []
        confirmed = false
        trackingStatus = "—"
    }
}

#Preview {
    ContentView()
}

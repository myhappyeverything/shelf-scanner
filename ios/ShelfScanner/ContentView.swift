import SwiftUI
import VisionKit

struct ContentView: View {
    @State private var title = ""
    @State private var scanning = false
    @State private var highlights: [Quad] = []
    @State private var matchFound = false
    @FocusState private var titleFocused: Bool

    private var tokens: [String] { FuzzyMatcher.targetTokens(title) }

    private var scannerReady: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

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
                DataScannerView(targetTokens: tokens,
                                highlights: $highlights,
                                matchFound: $matchFound)
                HighlightOverlay(quads: highlights)
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var placeholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 54))
                .foregroundStyle(.secondary)
            Text(placeholderText)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 32)
        }
    }

    private var placeholderText: String {
        if !scannerReady {
            return "Live scanning needs a real iPhone (camera + Neural Engine). Run on a device to try it."
        }
        return "Enter a title and tap Scan, then slowly pan across the shelf."
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(matchFound ? Color.green : Color.secondary)
            Spacer()
            if scanning {
                Button {
                    // TODO: capture current frame and call CloudFallback.locate(...)
                } label: {
                    Label("Search harder", systemImage: "cloud")
                }
                .font(.subheadline)
                .disabled(!CloudFallback.isConfigured)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
    }

    private var statusColor: Color {
        if matchFound { return .green }
        return scanning ? .green.opacity(0.6) : .secondary
    }

    private var statusText: String {
        if !scanning { return "Enter a title to begin." }
        if matchFound { return "Found it — highlighted on the shelf." }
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
        highlights = []
        matchFound = false
    }
}

#Preview {
    ContentView()
}

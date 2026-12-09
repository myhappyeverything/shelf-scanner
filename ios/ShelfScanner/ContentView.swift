import SwiftUI
import ARKit

struct ContentView: View {
    private enum Mode { case home, scanning }

    @State private var mode: Mode = .home
    @State private var title = ""
    @State private var confirmed = false
    @State private var boxes: [OverlayBox] = []
    @State private var marker: FoundMarker?
    @State private var recognized: [ScannedText] = []
    @State private var trackingStatus = "—"
    @State private var showDiagnostics = false
    @FocusState private var titleFocused: Bool

    private var tokens: [String] { FuzzyMatcher.targetTokens(title) }
    private var scannerReady: Bool { ARWorldTrackingConfiguration.isSupported }

    var body: some View {
        ZStack {
            backdrop
            chrome
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: mode)
        .onChange(of: confirmed) { _, now in if now { Haptics.success() } }
        .onChange(of: titleFocused) { _, focused in
            if focused && mode == .home { startScanning() }
        }
    }

    // MARK: - Backdrop (gradient at home, camera while scanning)

    @ViewBuilder private var backdrop: some View {
        if mode == .scanning && scannerReady {
            ZStack {
                Color.black
                ARScannerView(targetTokens: tokens,
                              recognized: $recognized,
                              boxes: $boxes,
                              confirmed: $confirmed,
                              marker: $marker,
                              trackingStatus: $trackingStatus)
                BoxesOverlay(boxes: boxes, debug: showDiagnostics)
                MarkerOverlay(marker: marker)
                if !confirmed { ViewfinderFrame() }
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { titleFocused = false }
        } else if mode == .scanning {
            unsupported
        } else {
            Theme.homeGradient.ignoresSafeArea()
        }
    }

    private var unsupported: some View {
        ZStack {
            Theme.homeGradient.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "camera.metering.unknown")
                    .font(.system(size: 52)).foregroundStyle(.white.opacity(0.9))
                Text("This needs a real iPhone (ARKit + camera). Run on a device to try it.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 36)
            }
        }
    }

    // MARK: - Chrome (search + overlays)

    private var chrome: some View {
        VStack(spacing: 18) {
            if mode == .home {
                Spacer(minLength: 0)
                hero.transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            searchRow
                .padding(.horizontal, 20)
                .padding(.top, mode == .scanning ? 8 : 0)

            if mode == .home {
                Text("Tap to start, then point at a shelf.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            } else {
                if let banner = scanStatus {
                    StatusPill(text: banner.text, found: banner.found)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer(minLength: 0)
                if showDiagnostics { diagnosticsPanel }
                bottomBar
            }
        }
        .padding(.top, mode == .home ? 0 : 6)
    }

    private var hero: some View {
        VStack(spacing: 16) {
            LogoMark(size: 78)
            Text("Shelf Scanner")
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
            Text("Point your camera at a shelf and find any book in seconds.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.82))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 44)
        }
    }

    private var searchRow: some View {
        HStack(spacing: 10) {
            SearchField(text: $title, focused: $titleFocused) { titleFocused = false }
            if mode == .scanning {
                CircleIconButton(systemName: "xmark") { stop() }
                    .transition(.scale.combined(with: .opacity))
            }
        }
    }

    private var bottomBar: some View {
        HStack {
            Button {
                // TODO: capture a high-res frame → CloudFallback.locate(...)
            } label: {
                Label("Search harder", systemImage: "cloud")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(CloudFallback.isConfigured ? 1 : 0.4))
            }
            .disabled(!CloudFallback.isConfigured)
            Spacer()
            CircleIconButton(systemName: showDiagnostics ? "ladybug.fill" : "ladybug",
                             tint: showDiagnostics ? Theme.success : .white) {
                showDiagnostics.toggle()
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    // MARK: - Diagnostics

    private var diagnosticsPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Matching: " + (tokens.isEmpty ? "—" : tokens.joined(separator: " · ")))
                .foregroundStyle(.white)
            Text("Tracking: \(trackingStatus)  ·  \(recognized.count) item(s)")
                .foregroundStyle(.white.opacity(0.65))
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(recognized) { t in
                        Text((t.matched ? "✓ " : "• ") + t.transcript)
                            .foregroundStyle(t.matched ? Theme.success : .white.opacity(0.85))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 140)
        }
        .font(.caption2.monospaced())
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
    }

    // MARK: - Status text

    private var scanStatus: (text: String, found: Bool)? {
        if tokens.isEmpty { return ("Type a title to search", false) }
        if let m = marker, !m.onScreen { return ("Found — follow the arrow", true) }
        if confirmed { return ("Found it", true) }
        return ("Scanning… pan slowly", false)
    }

    // MARK: - Actions

    private func startScanning() {
        withAnimation { mode = .scanning }
    }

    private func stop() {
        titleFocused = false
        boxes = []
        marker = nil
        recognized = []
        confirmed = false
        trackingStatus = "—"
        withAnimation { mode = .home }
    }
}

#Preview {
    ContentView()
}

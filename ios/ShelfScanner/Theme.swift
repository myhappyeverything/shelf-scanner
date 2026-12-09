import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// App-wide design tokens, so colors/spacing stay consistent.
enum Theme {
    static let accent = Color(red: 0.357, green: 0.341, blue: 0.902)   // indigo
    static let accentSoft = Color(red: 0.498, green: 0.471, blue: 0.957)
    static let success = Color(red: 0.22, green: 0.84, blue: 0.60)      // emerald

    /// Home-screen background gradient (matches the app icon).
    static let homeGradient = LinearGradient(
        colors: [Color(red: 0.33, green: 0.31, blue: 0.90),
                 Color(red: 0.42, green: 0.22, blue: 0.78)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    enum Radius {
        static let field: CGFloat = 16
        static let card: CGFloat = 22
        static let pill: CGFloat = 999
    }
}

/// Lightweight haptics.
enum Haptics {
    static func success() {
        #if canImport(UIKit)
        let g = UINotificationFeedbackGenerator()
        g.notificationOccurred(.success)
        #endif
    }
    static func tap() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}

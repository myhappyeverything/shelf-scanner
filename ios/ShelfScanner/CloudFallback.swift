import UIKit

/// Cloud "Search harder" fallback.
///
/// When on-device OCR can't find the book (stylized spine, glare, steep angle),
/// this sends the current frame to a vision-LLM (Claude) to locate the title
/// semantically and return its bounding box.
///
/// Not wired up yet — it needs an Anthropic API key. For a prototype, load the
/// key from an untracked config; for a shipped app, route through a small proxy
/// so the key is never embedded in the binary.
enum CloudFallback {

    enum Outcome {
        case notConfigured
        case notVisible
        /// Bounding box in normalized image coordinates (0–1, origin top-left).
        case found(box: CGRect)
        case error(String)
    }

    /// Flip to true once a key/proxy is available (see `locate`).
    static var isConfigured: Bool { false }

    /// Ask the vision model to locate `title` in `image`.
    static func locate(title: String, in image: UIImage) async -> Outcome {
        guard isConfigured else { return .notConfigured }
        // TODO:
        //  1. JPEG-encode `image` (downscale to ~1280px long side to limit upload).
        //  2. POST to the Anthropic Messages API with the image + a prompt asking
        //     for the normalized bounding box of `title`, or "not visible".
        //  3. Parse the model's response into `.found(box:)` / `.notVisible`.
        return .notConfigured
    }
}

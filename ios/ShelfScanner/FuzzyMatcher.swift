import Foundation

/// Fuzzy title matching, ported from the validated web prototype.
///
/// The job: given the text of one recognized spine (e.g. "BLACK LEOPARD RED
/// WOLF") and the title the user is hunting for, decide whether this is their
/// book — tolerating OCR noise, missing words, and run-together tokens.
enum FuzzyMatcher {

    private static let stopWords: Set<String> =
        ["the", "a", "an", "of", "and", "or", "to", "in", "for"]

    /// How close a single word must be (0–1) to count as matching a target token.
    /// Raised from 0.72 so near-misses like "golf" vs "wolf" (0.75) no longer pass.
    static let wordSimilarityThreshold = 0.82

    // MARK: - Normalization

    /// Lowercase, strip punctuation to spaces, collapse whitespace.
    static func normalize(_ s: String) -> String {
        let mapped = s.lowercased().map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == " ") ? ch : " "
        }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }

    /// The significant words of the target (drop short/stop words).
    static func targetTokens(_ s: String) -> [String] {
        normalize(s)
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count >= 3 && !stopWords.contains($0) }
    }

    // MARK: - Similarity

    static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        let m = a.count, n = b.count
        if m == 0 { return n }
        if n == 0 { return m }
        var prev = Array(0...n)
        var cur = [Int](repeating: 0, count: n + 1)
        for i in 1...m {
            cur[0] = i
            for j in 1...n {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[n]
    }

    static func similarity(_ a: String, _ b: String) -> Double {
        if a.isEmpty || b.isEmpty { return 0 }
        let d = levenshtein(Array(a), Array(b))
        return 1 - Double(d) / Double(max(a.count, b.count))
    }

    /// Score one target token against one recognized word. Full containment of
    /// the target token in the word is a strong hit (rescues "wolf" inside
    /// "redwolf"/"wolff"); the reverse (word inside token) only counts when the
    /// word is substantial, so short fragments like "red" don't match "fred".
    /// Otherwise fall back to edit-distance similarity.
    static func tokenScore(_ token: String, _ word: String) -> Double {
        if word.contains(token) { return 1 }
        if word.count >= 4, token.contains(word) { return 1 }
        return similarity(token, word)
    }

    // MARK: - Matching

    /// Fraction of target tokens found among the recognized words (0–1).
    static func matchScore(recognizedWords: [String], tokens: [String]) -> Double {
        guard !tokens.isEmpty else { return 0 }
        var hits = 0
        for token in tokens {
            var best = 0.0
            for word in recognizedWords {
                best = max(best, tokenScore(token, word))
            }
            if best >= wordSimilarityThreshold { hits += 1 }
        }
        return Double(hits) / Double(tokens.count)
    }

    /// Does this recognized spine text satisfy the target? Require most of a
    /// multi-word title, or a solid hit on a single-word title.
    static func isMatch(recognizedText: String, tokens: [String]) -> Bool {
        guard !tokens.isEmpty else { return false }
        let words = normalize(recognizedText).split(separator: " ").map(String.init)
        let score = matchScore(recognizedWords: words, tokens: tokens)
        let need = tokens.count == 1 ? 1.0 : 0.6
        return score >= need
    }
}

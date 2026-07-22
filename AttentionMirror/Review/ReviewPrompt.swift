import Foundation

/// The system prompts, versioned in their filenames (0040):
/// `Prompts/review-prompt-vN.txt`. Every lab rating records the version it
/// ran against, so prompt regressions are attributable.
/// - v1: the neutral baseline.
/// - v2: v1, but `noticing` may close as a quiet question.
/// - v3: the playful one. Dry wit and editorializing about the situation
///   (apps, hours, arithmetic), never about the person; grounding rules
///   identical, "a joke is never worth a wrong number".
enum ReviewPrompt {
    static let versions = ["v1", "v2", "v3"]
    static let current = "v3"

    /// Appended to the system prompt when the lab runs the paragraph arm of
    /// the sections-vs-paragraph A/B (0040).
    static let paragraphInstruction =
        "For this review, write one plain paragraph of at most 100 words in " +
        "the paragraph field, and leave headline, changed, steady and " +
        "noticing as empty strings and empty arrays."

    static func text(version: String) -> String {
        guard let url = DigestFixtures.bundle
                .url(forResource: "review-prompt-\(version)", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            assertionFailure("missing review-prompt-\(version).txt")
            return ""
        }
        return text
    }
}

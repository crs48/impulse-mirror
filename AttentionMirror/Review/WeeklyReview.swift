import Foundation

/// One weekly review, regardless of who wrote it (0039/0040). The same four
/// sections are the OpenRouter JSON schema, the template writer's output, and
/// (later, 0039 Track B) the PCC `@Generable` shape — so the UI has exactly one
/// rendering path and blind lab cards are indistinguishable by structure.
struct WeeklyReview: Codable, Equatable {
    var headline: String       // one sentence, the week in a glance
    var changed: [String]      // up to 3 observations that differ from the prior week
    var steady: [String]       // up to 3 that held
    var noticing: String       // one sentence, the most interesting single finding
    /// The sections-vs-paragraph A/B (0040): when the lab asks for paragraph
    /// mode, the model writes here and leaves the arrays empty. Nullable in the
    /// schema so strict structured output accepts both shapes.
    var paragraph: String?

    /// Everything user-visible, joined for linting and word counts.
    var allText: String {
        ([headline] + changed + steady + [noticing] + [paragraph ?? ""])
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static let empty = WeeklyReview(headline: "", changed: [], steady: [],
                                    noticing: "", paragraph: nil)
}

import Foundation

/// The reflection screen's own words, in one place (0088).
///
/// Extracted the moment a second surface needed to ask the same thing: the
/// Minimal style's push notification carries the question in its body, and an
/// early draft of that feature had it asking "Why Reddit, just now?" — a
/// second, slightly different question, in a register the app does not use.
/// A product has one question or it has two; this file is what keeps it at
/// one.
///
/// The same reasoning as `PausePhrase`: the scope is injected (which app), the
/// wording never is.
enum QuickReflectionCopy {
    /// The intercept's question, last reworded 2026-09-06. Asked by the
    /// reflection screen and, since 0088, by the notification that stands in
    /// for it.
    static func prompt(app: String) -> String {
        "What impulse brought you to \(app) just now?"
    }

    /// The after-closing question (0087's prototype), here for the same
    /// reason: so the two questions are visibly two, and neither drifts.
    static func closePrompt(app: String) -> String {
        "You just left \(app). What did you notice?"
    }

    /// The field's placeholder on the reflection screen, where a mic sits
    /// beside the keyboard and both are ways of answering.
    ///
    /// Was "say it however it comes out" until 2026-09-07 (Ananta: "I
    /// strongly dislike that phrase"). It performed permission, which is the
    /// voice this app keeps out of everything else it says, and a placeholder
    /// has one job: say what the empty box takes.
    static let placeholder = "Type or speak"

    /// The notification reply field's placeholder. Not the same string,
    /// because there is no mic in a notification and an instruction that
    /// offers one is a small lie.
    static let replyPlaceholder = "Type your answer"
}

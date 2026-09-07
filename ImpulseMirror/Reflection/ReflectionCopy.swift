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

    /// The field's placeholder, and the notification reply field's, which
    /// should feel like the same invitation because it is the same one.
    static let placeholder = "say it however it comes out"
}

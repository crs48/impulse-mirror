import Foundation

/// The reflection screen's own words, in one place (0090).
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
    /// reflection screen and, since 0090, by the notification that stands in
    /// for it.
    static func prompt(app: String) -> String {
        "What impulse brought you to \(app) just now?"
    }

    /// The after-closing question (0087's prototype), here for the same
    /// reason: so the two questions are visibly two, and neither drifts.
    static func closePrompt(app: String) -> String {
        "You just left \(app). What did you notice?"
    }

    /// The empty field's invitation, on the reflection screen and in the
    /// notification's reply box.
    ///
    /// Two rewrites to get here. "Say it however it comes out" was the
    /// original and Ananta strongly disliked it; "Type or speak" replaced it
    /// and was worse for a reason worth keeping written down — it described
    /// the input method for a box that only takes typing, and it threw away
    /// the thing the original was actually for. **The invitation is to write
    /// without composing.** That is the whole point of the field: a reach is
    /// a half-formed thing, and a field that reads as a form gets answered
    /// like one.
    ///
    /// Ananta's wording, 2026-09-07. The second clause is not comfort: these
    /// words stay on the device unless the person exports them, and someone
    /// deciding how honest to be deserves to know that at the moment they decide.
    ///
    /// Lowercase on purpose, as the original was: a placeholder that
    /// sentence-cases itself reads as an instruction.
    static let placeholder = "type freely, this is just for you"
}

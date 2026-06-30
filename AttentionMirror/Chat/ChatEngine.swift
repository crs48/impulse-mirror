import Foundation

/// One assistant turn, engine-agnostic (0020). The kept seam: the engine produces
/// this shape and `ReflectionChatView` renders it, so the engine can change without
/// the UI changing. After 0024 there's a single engine — `DialogueTreeEngine`.
struct DirectorTurn {
    let message: String
    /// Tappable suggested replies — after 0024, the current dialogue node's simple
    /// `Choice`s (the *only* chips besides the menu of agency).
    var suggestedReplies: [String] = []
    /// Whether the engine has somewhere further to go — drives the "Go deeper" chip.
    var canDeepen: Bool = true
    /// 0025 — when set, this turn renders an interactive **probe module** (by id)
    /// inline instead of plain chips; the captured value can value-route the tree.
    var module: String? = nil
}

/// The "assistant" behind the chat. After 0024 there is one implementation —
/// `DialogueTreeEngine`, which walks a pre-authored `DialogueNode` graph. The
/// protocol is kept so the UI stays engine-agnostic and a future *paid* AI rung
/// could slot in behind the same shape (ranking/routing among authored trees,
/// never generating text).
protocol ChatEngine {
    /// Produce the assistant's next turn.
    /// - `userText`: the latest user message — the reason on the first turn, a reply
    ///   after that, or `nil` when the user tapped "Go deeper" (asked the assistant
    ///   to prompt them without saying anything).
    /// - `step`: how many assistant turns have already happened this introspection
    ///   (the scripted engine walks its sequence by this).
    /// - `history`: a compact running transcript (the user/assistant lines so far),
    ///   for engines that want context.
    /// Returns `nil` only when the engine has nothing further (scripted exhausted);
    /// the caller then drops "Go deeper".
    func turn(userText: String?, canonicalKey: String, step: Int,
              target: Target, history: [String]) async -> DirectorTurn?
}

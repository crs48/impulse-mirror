import Foundation
import Observation

/// One assistant turn, engine-agnostic (0020). The scripted floor and the
/// Foundation Models rung both produce this shape, so `ReflectionChatView` renders
/// them identically.
struct DirectorTurn {
    let message: String
    /// Tappable suggested replies the user can pick to continue (mostly the AI rung;
    /// the scripted floor leans on free-text + "Go deeper").
    var suggestedReplies: [String] = []
    /// Whether the engine has somewhere further to go — drives the "Go deeper" chip.
    var canDeepen: Bool = true
}

/// The "assistant" behind the chat (0020). Two implementations — `ScriptedEngine`
/// (deterministic, always available) and `FoundationModelEngine` (on-device Apple
/// Intelligence, iOS 26) — share this protocol so the UI is engine-agnostic.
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

/// User-tunable introspection settings (0020). `aiGuided` lets the on-device
/// Apple-Intelligence rung drive the conversation when the device supports it;
/// off (or unsupported) falls back to the scripted flows. Default ON.
@MainActor
@Observable
final class IntrospectionSettings {
    static let shared = IntrospectionSettings()
    private let aiKey = "introspection.aiGuided"
    var aiGuided: Bool { didSet { UserDefaults.standard.set(aiGuided, forKey: aiKey) } }
    private init() {
        aiGuided = (UserDefaults.standard.object(forKey: aiKey) as? Bool) ?? true
    }
}

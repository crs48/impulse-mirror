import Foundation

/// Remembers which variation of a node's prompt pool was shown last, per
/// `(tree, node)`, so `DialogueTreeEngine` can **avoid repeating the last-seen
/// wording** across visits (0027). Injected (default `nil`) so the engine stays a
/// pure, deterministic function of `(tree, seed, step)` for tests and the standalone
/// dialogue-check — only the app wires a real, persisted memory.
protocol PhrasingMemory: AnyObject {
    func lastPromptIndex(tree: String, node: String) -> Int?
    func recordPromptIndex(tree: String, node: String, index: Int)
}

/// `UserDefaults`-backed avoid-last-seen memory (0027) — a few tiny ints; cheap and
/// good enough that repeats feel fresh without a database.
final class DefaultPhrasingMemory: PhrasingMemory {
    static let shared = DefaultPhrasingMemory()
    private let defaults = UserDefaults.standard
    private func key(_ tree: String, _ node: String) -> String { "phrasing.\(tree).\(node)" }

    func lastPromptIndex(tree: String, node: String) -> Int? {
        defaults.object(forKey: key(tree, node)) as? Int
    }
    func recordPromptIndex(tree: String, node: String, index: Int) {
        defaults.set(index, forKey: key(tree, node))
    }
}

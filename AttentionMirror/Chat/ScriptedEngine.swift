import Foundation

/// The deterministic, always-available introspection engine (0020) — the floor for
/// devices without Apple Intelligence. It walks the per-canonical sequence in
/// `IntrospectionFlows`: an acknowledging reflection first, then one deepening
/// question per "Go deeper" (or per user reply), prefixed with a brief reflective
/// acknowledgement when the user actually answered. Honest about being scripted; no
/// network, no model, instant.
struct ScriptedEngine: ChatEngine {
    func turn(userText: String?, canonicalKey: String, step: Int,
              target: Target, history: [String]) async -> DirectorTurn? {
        let questions = IntrospectionFlows.deepenings(canonicalKey)

        // Turn 0: the reflection that follows the named reason.
        if step == 0 {
            return DirectorTurn(message: IntrospectionFlows.reflection(canonicalKey),
                                suggestedReplies: [],
                                canDeepen: !questions.isEmpty)
        }

        // Turns 1…N: the deepening questions, in order.
        let index = step - 1
        guard index < questions.count else { return nil }   // sequence exhausted
        let question = questions[index]
        // If the user typed/spoke an answer (vs just tapping "Go deeper"), open with a
        // short reflection so it feels heard rather than canned.
        let message = (userText?.isEmpty == false)
            ? "\(IntrospectionFlows.ack(step: step)) \(question)"
            : question
        return DirectorTurn(message: message,
                            suggestedReplies: [],
                            canDeepen: index + 1 < questions.count)
    }
}

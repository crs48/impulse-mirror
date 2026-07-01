import Foundation

/// The **only** introspection engine after AI removal (0024). Walks a `DialogueNode`
/// graph and produces the engine-agnostic `DirectorTurn` the chat already renders,
/// so `ReflectionChatView` barely changes. Held for the session by the view, so the
/// current node and the visited `path` persist across turns.
///
/// Two methods are the **only** seams a future *paid* AI would fill — and both
/// **rank / route among our authored nodes, never generate text**:
/// `DialogueDirector.selectTree` (which tree) and `advance(...)` (which next node a
/// free answer routes to). Today both are deterministic and on-device.
final class DialogueTreeEngine: ChatEngine {
    let tree: DialogueTree
    private let seed: UInt64
    private let memory: PhrasingMemory?     // 0027 — avoid repeating the last-seen wording
    /// 0027 — momentary state guards are evaluated against; set by the view before each
    /// turn. `nil` ⇒ no guard filtering (every edge shown), which keeps tests + the
    /// dialogue-check pure.
    var guardContext: GuardContext?
    private(set) var current: String
    private(set) var path: [String]

    init(tree: DialogueTree, seed: UInt64, memory: PhrasingMemory? = nil) {
        self.tree = tree
        self.seed = seed
        self.memory = memory
        self.current = tree.entry
        self.path = tree.entry.isEmpty ? [] : [tree.entry]
    }

    /// Restore a previously captured position (rewind / undo — 0026). The `path` is
    /// the authoritative breadcrumb; `current` is its last node. Safe because the
    /// tree and seed are immutable for the session, so a restored position
    /// reproduces the *same* turns it produced the first time through — re-answering
    /// simply re-walks the deterministic branch.
    func restore(path: [String]) {
        self.path = path
        self.current = path.last ?? tree.entry
    }

    /// `treeId:nodeId` — stamped onto each assistant `ChatMessage.actionKey` so the
    /// transcript is replayable per node, and read for the terminal `Attempt`.
    var treeId: String { tree.id }
    var nodePathString: String { path.joined(separator: ">") }
    var location: String { "\(tree.id):\(current)" }

    func turn(userText: String?, canonicalKey: String, step: Int,
              target: Target, history: [String]) async -> DirectorTurn? {
        // Turn 0: present the entry node (the reason was just named; its text is
        // already captured for the Attempt, so we don't route on it here).
        if step == 0 {
            guard let node = tree.node(current) else { return nil }
            return present(node, step: step)
        }
        // Later turns: advance from the user's input — a tapped Choice label or free
        // text — or follow the deepen branch when they tapped "Go deeper" (no input).
        switch advance(from: current, input: userText) {
        case .to(let id):
            current = id
            path.append(id)
        case .exhausted:
            return nil                          // leaf reached → graceful close
        }
        guard let node = tree.node(current) else { return nil }
        return present(node, step: step)
    }

    private enum Advance { case to(String), exhausted }

    /// Resolve the next node from an answer. Order: an exact tapped-choice label,
    /// then free-text keyword routing, then the generic deepen branch — so a typed
    /// answer **never dead-ends** (worst case it lands on a generic deepen).
    private func advance(from id: String, input: String?) -> Advance {
        guard let node = tree.node(id) else { return .exhausted }
        guard let raw = input?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return node.deepen.map { .to($0) } ?? .exhausted        // "Go deeper"
        }
        let lower = raw.lowercased()
        // 1) exact tapped-choice label (a leaf choice ends the tree); guarded-off
        //    choices aren't offered, so they can't be matched (0027).
        if let choice = node.choices.first(where: {
            $0.label.lowercased() == lower && passesGuard(node, "choice:\($0.label)")
        }) {
            return choice.next.map { .to($0) } ?? .exhausted
        }
        // 2) free-text keyword routing  ← the paid-AI seam (rank our nodes for `raw`).
        if let route = node.routes.first(where: { r in
            passesGuard(node, "route:\(r.next)") && r.keywords.contains { lower.contains($0) }
        }) {
            return .to(route.next)
        }
        // 3) generic deepen fallback — no dead ends.
        return node.deepen.map { .to($0) } ?? .exhausted
    }

    /// Advance after an interactive **probe module** was answered (0025): the captured
    /// value picks the first matching value-route, else the node's `deepen`; nil if
    /// neither (graceful close). Default-routes through `deepen`, so a probe node that
    /// declares no value-routes simply logs and continues.
    func resolveProbe(value: Double?, step: Int) -> DirectorTurn? {
        guard let node = tree.node(current) else { return nil }
        let next: String? = {
            if let v = value, let route = node.valueRoutes.first(where: { v >= $0.lo && v <= $0.hi }) {
                return route.next
            }
            return node.deepen
        }()
        guard let nextId = next, let nextNode = tree.node(nextId) else { return nil }
        current = nextId
        path.append(nextId)
        return present(nextNode, step: step)
    }

    private func present(_ node: DialogueNode, step: Int) -> DirectorTurn {
        if let probe = node.probe {     // 0025 — render an interactive module instead of chips
            return DirectorTurn(message: phrasing(node, step: step),
                                suggestedReplies: [],
                                canDeepen: false,
                                module: probe)
        }
        return DirectorTurn(message: phrasing(node, step: step),
                            suggestedReplies: offeredChoiceLabels(at: node),   // guarded-off choices hidden
                            canDeepen: node.deepen != nil)
    }

    /// The choices a node currently offers, with guards applied (0027). Exposed for
    /// tests; `present` uses it so a night-only or low-energy-only choice appears only
    /// when its condition holds.
    func offeredChoiceLabels(at nodeId: String) -> [String] {
        guard let node = tree.node(nodeId) else { return [] }
        return offeredChoiceLabels(at: node)
    }
    private func offeredChoiceLabels(at node: DialogueNode) -> [String] {
        node.choices.filter { passesGuard(node, "choice:\($0.label)") }.map(\.label)
    }

    /// A guard passes when there's no guard for the edge, no context to judge with, or
    /// the condition holds.
    private func passesGuard(_ node: DialogueNode, _ key: String) -> Bool {
        guard let g = node.guards[key] else { return true }
        guard let ctx = guardContext else { return true }
        return ctx.passes(g)
    }

    /// Seeded, **weighted** pick from the node's variation pool, biased away from the
    /// **last-seen** wording (0027) so repeats stay fresh. Deterministic given
    /// `(seed, step, node)` and the memory state — with no memory it's a pure function,
    /// which keeps the tests and the standalone dialogue-check reproducible.
    private func phrasing(_ node: DialogueNode, step: Int) -> String {
        let prompts = node.prompts
        guard !prompts.isEmpty else { return "" }
        guard prompts.count > 1 else { return prompts[0] }
        let avoid = memory?.lastPromptIndex(tree: tree.id, node: node.id)
        let index = Self.pickVariant(count: prompts.count, weights: node.effectiveWeights,
                                     seed: seed &+ UInt64(step) &+ Self.salt(node.id), avoid: avoid)
        memory?.recordPromptIndex(tree: tree.id, node: node.id, index: index)
        return prompts[index]
    }

    /// Deterministic weighted choice over `[0, count)`. If it lands on `avoid` (the
    /// last-shown variant) and there's an alternative, rotate one step so a repeat
    /// visit doesn't echo the previous wording.
    static func pickVariant(count: Int, weights: [Double], seed: UInt64, avoid: Int?) -> Int {
        guard count > 1 else { return 0 }
        let w = (weights.count == count && weights.allSatisfy { $0 > 0 })
            ? weights : Array(repeating: 1.0, count: count)
        let total = w.reduce(0, +)
        let r = Double(seed % 1_000_000) / 1_000_000 * total
        var acc = 0.0, index = count - 1
        for i in 0..<count { acc += w[i]; if r < acc { index = i; break } }
        if let avoid, avoid == index { index = (index + 1) % count }
        return index
    }

    /// A stable per-node salt (FNV-1a) so different nodes vary independently within a
    /// session rather than all keying off the same `seed &+ step`.
    private static func salt(_ nodeId: String) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        for b in nodeId.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return h
    }
}

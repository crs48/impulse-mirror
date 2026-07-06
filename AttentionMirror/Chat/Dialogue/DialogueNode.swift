import Foundation

/// One node in a dialogue tree (0024). A node is a prompt the assistant says, a few
/// **simple** choices the user can tap, and a router for off-the-cuff free text.
///
/// This value type is **the runtime contract** — the Swift DSL (`DialogueBuilder`),
/// a future JSON `JourneyPack` (0003), or an imported Ink/Yarn script all produce
/// this same shape, so the engine never has to change when the authoring format does.
struct DialogueNode: Identifiable, Hashable {
    let id: String
    /// Variation pool — 1…n complete phrasings; the engine picks one (seeded) to
    /// fight habituation. The **first** is the canonical wording for diffs/diagrams.
    let prompts: [String]
    /// The ONLY chips shown for this node (besides the agency menu). Keep it simple.
    let choices: [Choice]
    /// Free-text routing: ordered keyword matchers → next node id.
    let routes: [Route]
    /// Where an unmatched free answer (or "Go deeper") goes; nil = nowhere further.
    let deepen: String?
    /// 0025 — an interactive **probe module** id (`ProbeCatalog`). When set, this node
    /// renders the module instead of plain chips; the captured value drives `valueRoutes`.
    let probe: String?
    /// 0025 — numeric routing for a probe answer: the first range that contains the
    /// captured value picks `next`; otherwise the node falls back to `deepen`.
    let valueRoutes: [ValueRoute]
    /// 0027 — optional per-prompt weights (parallel to `prompts`). Empty or mismatched
    /// ⇒ uniform. Lets the YAML author bias the variation pool toward a favourite line.
    let promptWeights: [Double]
    /// 0027 — optional **guards** gating a choice/route on momentary state. Keyed
    /// `"choice:<label>"` or `"route:<nextId>"`; a key absent ⇒ always available. The
    /// engine drops a guarded edge whose condition is false (never dead-ends: `deepen`
    /// remains the unguarded floor).
    let guards: [String: Guard]

    /// A condition on a captured signal, the hour, or a streak (0027). e.g. the last
    /// `energy` reading `< 0.4`, or `hour >= 22`.
    struct Guard: Hashable {
        let signal: String   // a StateSignal key, or the reserved "hour" / "streak"
        let op: String       // ">=" | ">" | "<=" | "<" | "=="
        let value: Double
    }

    init(id: String, prompts: [String], choices: [Choice] = [], routes: [Route] = [],
         deepen: String? = nil, probe: String? = nil, valueRoutes: [ValueRoute] = [],
         promptWeights: [Double] = [], guards: [String: Guard] = [:]) {
        self.id = id
        self.prompts = prompts
        self.choices = choices
        self.routes = routes
        self.deepen = deepen
        self.probe = probe
        self.valueRoutes = valueRoutes
        self.promptWeights = promptWeights
        self.guards = guards
    }

    /// Weights aligned to `prompts` — the authored weights when they match, else uniform.
    var effectiveWeights: [Double] {
        promptWeights.count == prompts.count && !prompts.isEmpty
            ? promptWeights : Array(repeating: 1, count: prompts.count)
    }

    /// A tappable reply baked into the tree. `next == nil` is a leaf — tapping it
    /// ends the tree and hands back to the menu of agency.
    struct Choice: Hashable {
        let label: String
        let next: String?
    }
    /// A free-text matcher: if the typed answer contains any keyword, route to `next`.
    struct Route: Hashable {
        let keywords: [String]   // lowercased substrings, any-match
        let next: String
    }
    /// A probe value-route: value in `[lo, hi)` → `next`.
    struct ValueRoute: Hashable {
        let lo: Double
        let hi: Double
        let next: String
    }

    /// A terminal reflection: nothing tappable leads onward and there's no deepen.
    var isLeaf: Bool {
        deepen == nil && choices.allSatisfy { $0.next == nil } && routes.isEmpty && valueRoutes.isEmpty
    }

    /// Every node id this node can reach in a single hop (for reachability analysis).
    var outgoing: [String] {
        choices.compactMap(\.next) + routes.map(\.next) + valueRoutes.map(\.next) + (deepen.map { [$0] } ?? [])
    }
}

/// A dialogue tree = an entry node plus its nodes, scoped so the `DialogueDirector`
/// can match it. Scope by `(appKey?, canonicalKey?, lens)`: an Instagram-specific
/// "bored / comparison" tree, or a generic per-reason tree that applies to any app.
struct DialogueTree: Identifiable, Hashable {
    let id: String
    let appKey: String?        // e.g. "instagram"; nil = applies to any app
    let canonicalKey: String?  // e.g. "bored"; nil = applies to any reason
    let lens: Lens             // the introspection angle (rotated for freshness)
    let entry: String          // entry node id
    let nodes: [String: DialogueNode]
    /// 0028 — optional research grounding: the app's named attention-mechanic and the
    /// habit-change move behind this tree, plus a citation. Surfaced only as a quiet
    /// "why we ask" the user can tap on the opening turn — never shown unprompted. Does
    /// not affect turn text or routing (determinism preserved).
    var research: Research? = nil

    /// One plain-language line about **the machine**, one about **the redirect**, and
    /// a **source** — links a tree to the research without lecturing in-chat (0028).
    struct Research: Hashable {
        let mechanic: String
        let move: String
        let source: String
    }

    /// "Introspect in different ways" — each tree carries one angle; the director
    /// rotates lenses across visits so repeats explore a different direction.
    enum Lens: String, CaseIterable, Hashable {
        case comparison    // social comparison / CBT reframe
        case body          // urge-surfing / RAIN / felt sense
        case values        // what you actually want / WOOP
        case timeSink      // the rabbit-hole / time awareness
        case autopilot     // habit / what prompted the reach
        case connection    // reaching for people
        case generic       // the default reflective angle
    }

    func node(_ id: String) -> DialogueNode? { nodes[id] }

    /// BFS of the node ids reachable from `entry`.
    var reachable: Set<String> {
        var seen: Set<String> = []
        var stack = [entry]
        while let id = stack.popLast() {
            guard !seen.contains(id), let n = nodes[id] else { continue }
            seen.insert(id)
            stack.append(contentsOf: n.outgoing)
        }
        return seen
    }

    /// Structural issues (Yarn-Spinner-style): dangling edges + unreachable nodes.
    /// Empty means the tree is well-formed. Used by the validator test and a DEBUG
    /// launch assertion so nuanced trees stay honest as they grow.
    func issues() -> [String] {
        var out: [String] = []
        let ids = Set(nodes.keys)
        if nodes[entry] == nil { out.append("\(id): entry '\(entry)' missing") }
        for n in nodes.values.sorted(by: { $0.id < $1.id }) {
            if n.prompts.isEmpty { out.append("\(id)/\(n.id): no prompt") }
            for c in n.choices {
                if let nx = c.next, !ids.contains(nx) {
                    out.append("\(id)/\(n.id): choice '\(c.label)' → missing '\(nx)'")
                }
            }
            for r in n.routes where !ids.contains(r.next) {
                out.append("\(id)/\(n.id): route → missing '\(r.next)'")
            }
            for v in n.valueRoutes where !ids.contains(v.next) {
                out.append("\(id)/\(n.id): value-route → missing '\(v.next)'")
            }
            if let d = n.deepen, !ids.contains(d) {
                out.append("\(id)/\(n.id): deepen → missing '\(d)'")
            }
            // 0027 — a node with any guarded edge must keep an unguarded floor
            // (`deepen`) so it can never dead-end when every guard is false.
            if !n.guards.isEmpty, n.deepen == nil {
                out.append("\(id)/\(n.id): has guarded edges but no unguarded `deepen` fallback")
            }
        }
        let orphans = ids.subtracting(reachable)
        if !orphans.isEmpty { out.append("\(id): unreachable nodes \(orphans.sorted())") }
        return out
    }
}

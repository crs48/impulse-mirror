import Foundation

/// A Swift `@resultBuilder` DSL so dialogue trees **read like trees** in source
/// (SwiftUI-style), compile-checked and type-safe, annotatable inline (0024). The
/// DSL is just sugar — it produces the plain `DialogueNode` graph that is the real
/// runtime contract, so a JSON pack (0003) or an Ink/Yarn import could target the
/// same graph without touching the engine.
///
/// ```swift
/// Tree(id: "generic.bored", reason: "bored", lens: .generic) {
///     Node("root") {
///         Say("Bored — fair. Of something, or just restless?")   // variation pool
///         Choice("Of something", goTo: "ofWhat")
///         Choice("Just restless", goTo: "surf")
///         Route(["everyone", "posts", "fomo"], goTo: "compare")  // free-text routing
///         Deepen("hoped")                                        // unmatched → here
///     }
///     // …more nodes…
/// }
/// ```

/// One element inside a `Node { … }` body.
enum DialogueElement {
    case prompts([String])
    case choice(label: String, next: String?)
    case route(keywords: [String], next: String)
    case deepen(String)
    case probe(String)                                   // 0025
    case valueRoute(lo: Double, hi: Double, next: String) // 0025
}

@resultBuilder
enum DialogueNodeBuilder {
    static func buildBlock(_ parts: DialogueElement...) -> [DialogueElement] { parts }
}

@resultBuilder
enum DialogueTreeBuilder {
    static func buildBlock(_ nodes: DialogueNode...) -> [DialogueNode] { nodes }
}

// MARK: - DSL verbs

/// The prompt's variation pool — pass 1+ complete phrasings; the engine picks one.
func Say(_ variants: String...) -> DialogueElement { .prompts(variants) }

/// A simple tappable choice → the next node id. `goTo: nil` is a leaf (→ agency menu).
func Choice(_ label: String, goTo next: String?) -> DialogueElement {
    .choice(label: label, next: next)
}

/// Route an off-the-cuff typed answer: if it contains any keyword, go to `goTo`.
func Route(_ keywords: [String], goTo next: String) -> DialogueElement {
    .route(keywords: keywords, next: next)
}

/// Where "Go deeper" (and an unmatched free answer) lands — the no-dead-end branch.
func Deepen(_ nodeId: String) -> DialogueElement { .deepen(nodeId) }

/// Render an interactive **probe module** at this node (0025) — `id` is a `ProbeCatalog` id.
/// (Named `Module` to avoid colliding with the `Probe` value type.)
func Module(_ probeId: String) -> DialogueElement { .probe(probeId) }

/// Branch on a probe's captured value: value in `range` → `goTo` (0025).
func RouteValue(_ range: ClosedRange<Double>, goTo next: String) -> DialogueElement {
    .valueRoute(lo: range.lowerBound, hi: range.upperBound, next: next)
}

// MARK: - Assemblers

/// Assemble a node from its DSL body.
func Node(_ id: String, @DialogueNodeBuilder _ body: () -> [DialogueElement]) -> DialogueNode {
    var prompts: [String] = []
    var choices: [DialogueNode.Choice] = []
    var routes: [DialogueNode.Route] = []
    var deepen: String?
    var probe: String?
    var valueRoutes: [DialogueNode.ValueRoute] = []
    for element in body() {
        switch element {
        case .prompts(let p):       prompts.append(contentsOf: p)
        case .choice(let l, let n): choices.append(.init(label: l, next: n))
        case .route(let k, let n):  routes.append(.init(keywords: k.map { $0.lowercased() }, next: n))
        case .deepen(let n):        deepen = n
        case .probe(let pid):       probe = pid
        case .valueRoute(let lo, let hi, let n): valueRoutes.append(.init(lo: lo, hi: hi, next: n))
        }
    }
    return DialogueNode(id: id, prompts: prompts, choices: choices, routes: routes,
                        deepen: deepen, probe: probe, valueRoutes: valueRoutes)
}

/// Assemble a tree. The **first** node is the entry.
func Tree(id: String,
          app: String? = nil,
          reason: String? = nil,
          lens: DialogueTree.Lens = .generic,
          @DialogueTreeBuilder _ body: () -> [DialogueNode]) -> DialogueTree {
    let nodes = body()
    let byId = Dictionary(nodes.map { ($0.id, $0) }) { first, _ in first }
    return DialogueTree(id: id, appKey: app, canonicalKey: reason, lens: lens,
                        entry: nodes.first?.id ?? "", nodes: byId)
}

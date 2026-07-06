import Foundation

/// The registry of every dialogue tree (0024) — generic per-reason floors plus the
/// bespoke per-app trees. The `DialogueDirector` selects from `all`; `fallback` is
/// the guaranteed tree when nothing else matches.
enum DialogueCatalog {

    /// Every tree — now **generated from the `*.dialogue.yaml` source** (0027) by
    /// `scripts/dialogue-gen`. The compiled `GeneratedTrees.all` keeps the runtime
    /// zero-dependency and type-checked; the copy lives in readable YAML.
    static let all: [DialogueTree] = GeneratedTrees.all

    /// The ultimate fallback — applies to any reason on any app.
    static let fallback: DialogueTree = GeneratedTrees.tree_generic_other

    static func tree(id: String) -> DialogueTree? { all.first { $0.id == id } }

    /// Signals a guard may reference (0027) — every probe's signal key plus the two
    /// reserved runtime signals. Used by `issues()` to reject typos at build time.
    static let knownSignals: Set<String> =
        Set(ProbeCatalog.all.map(\.signalKey)).union(["hour", "streak"])

    /// 0029 — `module:` ids that render an **action card** rather than a `ProbeCatalog`
    /// probe (the pull-out harness). Exempt from the probe-existence check. Kept as a
    /// literal (not `HarnessScheduler.armModuleId`) so the Foundation-only reachability
    /// CI lane compiles without the app's harness sources; the two must stay in sync.
    static let actionModuleIds: Set<String> = ["harness.arm"]

    /// 0028 tone-lint: shaming / absolutist phrasings the copy must never use — the
    /// app **redirects, it never judges**. A hit fails the build like any other issue,
    /// so the non-judgmental ethos is enforced, not just intended. A node can opt a
    /// deliberate reframe out with a trailing `[tone-ok]` marker (stripped at runtime).
    static let judgmentalTerms = [
        "you should", "shouldn't", " waste", "wasting", "addicted", "addiction",
        "too much", "just stop", "willpower", "bad habit", "pathetic", "lazy",
        "no excuse", "pull yourself",
    ]

    /// All structural problems across the catalog: per-tree dangling edges /
    /// orphans, plus duplicate tree ids. Empty means the whole catalog is
    /// well-formed. Backs the reachability unit test and the DEBUG launch assertion.
    static func issues(_ trees: [DialogueTree] = all) -> [String] {
        var out: [String] = []
        var seenIds: Set<String> = []
        for tree in trees {
            if !seenIds.insert(tree.id).inserted { out.append("duplicate tree id '\(tree.id)'") }
            out.append(contentsOf: tree.issues())
            for node in tree.nodes.values.sorted(by: { $0.id < $1.id }) {
                // 0025 — every probe a node references must exist in the ProbeCatalog
                // (0029 — unless it's a known action module like the harness).
                if let pid = node.probe, !Self.actionModuleIds.contains(pid),
                   ProbeCatalog.probe(pid) == nil {
                    out.append("\(tree.id)/\(node.id): probe → unknown '\(pid)'")
                }
                // 0027 — every guard must key off a known signal (or hour / streak).
                for (key, g) in node.guards.sorted(by: { $0.key < $1.key })
                where !Self.knownSignals.contains(g.signal) {
                    out.append("\(tree.id)/\(node.id): guard '\(key)' → unknown signal '\(g.signal)'")
                }
                // 0028 — tone-lint: keep the copy non-judgmental (redirect, don't judge).
                let text = node.prompts.joined(separator: " ").lowercased()
                if !text.contains("[tone-ok]") {
                    for term in Self.judgmentalTerms where text.contains(term) {
                        out.append("\(tree.id)/\(node.id): judgmental phrasing '\(term.trimmingCharacters(in: .whitespaces))' — redirect, don't judge (0028)")
                    }
                }
            }
        }
        return out
    }
}

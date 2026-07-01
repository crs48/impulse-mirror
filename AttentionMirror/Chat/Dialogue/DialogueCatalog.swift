import Foundation

/// The registry of every dialogue tree (0024) — generic per-reason floors plus the
/// bespoke per-app trees. The `DialogueDirector` selects from `all`; `fallback` is
/// the guaranteed tree when nothing else matches.
enum DialogueCatalog {

    static let all: [DialogueTree] =
        GenericReasonTrees.all + InstagramTrees.all + YouTubeTrees.all
        + TikTokTrees.all + RedditTrees.all + XTrees.all

    /// The ultimate fallback — applies to any reason on any app.
    static let fallback: DialogueTree = GenericReasonTrees.other

    static func tree(id: String) -> DialogueTree? { all.first { $0.id == id } }

    /// All structural problems across the catalog: per-tree dangling edges /
    /// orphans, plus duplicate tree ids. Empty means the whole catalog is
    /// well-formed. Backs the reachability unit test and the DEBUG launch assertion.
    static func issues() -> [String] {
        var out: [String] = []
        var seenIds: Set<String> = []
        for tree in all {
            if !seenIds.insert(tree.id).inserted { out.append("duplicate tree id '\(tree.id)'") }
            out.append(contentsOf: tree.issues())
            // 0025 — every probe a node references must exist in the ProbeCatalog.
            for node in tree.nodes.values.sorted(by: { $0.id < $1.id }) {
                if let pid = node.probe, ProbeCatalog.probe(pid) == nil {
                    out.append("\(tree.id)/\(node.id): probe → unknown '\(pid)'")
                }
            }
        }
        return out
    }
}

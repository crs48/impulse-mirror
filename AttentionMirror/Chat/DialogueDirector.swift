import Foundation

/// Selects the **entry dialogue tree** for an intercept (0024) — the "intelligently
/// look at your last selection" step. Reads the user's recent `Attempt`s and scores
/// candidates by `app-specific ∧ reason-specific ∧ not-just-used ∧ different-lens`,
/// with a seeded shuffle among ties so the same reason on the same app doesn't always
/// open the same tree. Pure data + a seed — no model.
///
/// This is the **first** of the two paid-AI seams: a future cloud model could replace
/// the scoring with a smarter *ranker over these same authored trees* — it never
/// generates a tree, only picks one.
enum DialogueDirector {

    @MainActor
    static func selectTree(appKey: String?,
                           canonicalKey: String,
                           recent: [Attempt],
                           seed: UInt64) -> DialogueTree {
        let lastTreeIds = Set(recent.prefix(2).compactMap(\.treeId))
        let lastLens = recentLens(recent)

        // Candidates: reason matches (or the tree is reason-agnostic) AND the tree is
        // generic or matches this app.
        let candidates = DialogueCatalog.all.filter { tree in
            (tree.canonicalKey == canonicalKey || tree.canonicalKey == nil)
                && (tree.appKey == nil || tree.appKey == appKey)
        }
        guard !candidates.isEmpty else { return DialogueCatalog.fallback }

        func score(_ tree: DialogueTree) -> Int {
            var s = 0
            if let key = tree.appKey, key == appKey { s += 4 }   // app-specific wins
            if tree.canonicalKey == canonicalKey { s += 2 }      // reason-specific over reason-agnostic
            if !lastTreeIds.contains(tree.id) { s += 2 }         // not one we just used
            if let lastLens, lastLens != tree.lens { s += 1 }    // rotate the introspection angle
            return s
        }

        let topScore = candidates.map(score).max() ?? 0
        let ties = candidates.filter { score($0) == topScore }.sorted { $0.id < $1.id }
        return ties[Int(seed % UInt64(max(ties.count, 1)))]      // seeded shuffle among equals
    }

    /// The lens of the most recent attempt's tree, if we can resolve it.
    @MainActor
    private static func recentLens(_ recent: [Attempt]) -> DialogueTree.Lens? {
        guard let id = recent.first?.treeId, let tree = DialogueCatalog.tree(id: id) else { return nil }
        return tree.lens
    }
}

extension Target {
    /// A stable lowercase key for matching per-app dialogue trees (0024), derived from
    /// the display name: "Instagram" → "instagram", "YouTube" → "youtube". Custom apps
    /// without a bespoke tree simply fall through to the generic per-reason floor.
    var appKey: String {
        displayName.lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init).joined()
    }
}

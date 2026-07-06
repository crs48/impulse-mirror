import XCTest
@testable import AttentionMirror

/// Keeps the dialogue trees honest as they grow (0024) — the Yarn-Spinner-style
/// reachability + dangling-edge analysis, plus the invariants the engine relies on.
final class DialogueTreeTests: XCTestCase {

    /// Every choice / route / deepen points at a real node, and no node is an orphan.
    func testCatalogHasNoStructuralIssues() {
        let issues = DialogueCatalog.issues()
        XCTAssertTrue(issues.isEmpty,
                      "Dialogue catalog has \(issues.count) issue(s):\n" + issues.joined(separator: "\n"))
    }

    /// The director can always resolve *some* tree for any canonical reason.
    func testEveryReasonResolvesToATree() {
        for reason in CanonicalReason.catalog.map(\.key) {
            let matches = DialogueCatalog.all.contains { $0.canonicalKey == reason || $0.canonicalKey == nil }
            XCTAssertTrue(matches, "no dialogue tree matches reason '\(reason)'")
        }
    }

    /// A free-text answer never dead-ends: every non-leaf node has somewhere to go.
    func testNonLeafNodesAlwaysHaveAnExit() {
        for tree in DialogueCatalog.all {
            for node in tree.nodes.values where !node.isLeaf {
                let hasOnward = node.deepen != nil
                    || !node.routes.isEmpty
                    || !node.valueRoutes.isEmpty
                    || node.choices.contains { $0.next != nil }
                XCTAssertTrue(hasOnward, "\(tree.id)/\(node.id) is non-leaf but goes nowhere")
            }
        }
    }

    /// Tree ids are unique (the director and the actionKey stamp rely on it).
    func testTreeIdsAreUnique() {
        let ids = DialogueCatalog.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "duplicate tree ids in the catalog")
    }

    // MARK: Probe modules (0025)

    /// The tired tree opens with an interactive energy probe that can branch the tree.
    func testTiredTreeOpensWithAProbe() {
        let tree = DialogueCatalog.tree(id: "generic.tired")!
        let entry = tree.node(tree.entry)
        XCTAssertEqual(entry?.probe, "energy.batt")
        XCTAssertFalse(entry?.valueRoutes.isEmpty ?? true)
        XCTAssertNotNil(ProbeCatalog.probe("energy.batt"))
    }

    /// A probe's captured value value-routes the engine to a different branch.
    func testProbeValueRoutesBranchTheTree() {
        let tree = DialogueCatalog.tree(id: "generic.tired")!   // entry "energyCheck" starts as `current`
        let low = DialogueTreeEngine(tree: tree, seed: 1).resolveProbe(value: 0.2, step: 1)
        XCTAssertTrue(low?.message.contains("Running low") ?? false, "low energy → lowEnergy branch")
        let ok = DialogueTreeEngine(tree: tree, seed: 1).resolveProbe(value: 0.8, step: 1)
        XCTAssertTrue(ok?.message.contains("tank") ?? false, "ok energy → okEnergy branch")
        // A skip (no value) falls back to the node's deepen — never a dead end.
        XCTAssertNotNil(DialogueTreeEngine(tree: tree, seed: 1).resolveProbe(value: nil, step: 1))
    }

    // MARK: Rewind (0026)

    /// Rewinding to a captured path restores the position, and re-answering from it
    /// reproduces the original next turn byte-for-byte (the engine is deterministic).
    func testRestoreReproducesTheNextTurn() {
        let tree = DialogueCatalog.tree(id: "generic.tired")!
        let eng = DialogueTreeEngine(tree: tree, seed: 7)
        let entryPath = eng.path                 // capture the entry position
        let first = eng.resolveProbe(value: 0.2, step: 1)   // advance one branch
        let afterPath = eng.path
        XCTAssertNotEqual(eng.current, tree.entry, "resolveProbe should advance the engine")

        eng.restore(path: entryPath)             // rewind
        XCTAssertEqual(eng.current, tree.entry)
        XCTAssertEqual(eng.path, entryPath)

        let replay = eng.resolveProbe(value: 0.2, step: 1)  // re-answer the same way
        XCTAssertEqual(replay?.message, first?.message, "same answer → identical turn")
        XCTAssertEqual(eng.path, afterPath, "same answer → identical path")
    }

    /// A different answer after a rewind walks a *different* branch.
    func testRewindThenDifferentAnswerBranches() {
        let tree = DialogueCatalog.tree(id: "generic.tired")!
        let eng = DialogueTreeEngine(tree: tree, seed: 7)
        let entryPath = eng.path
        let low = eng.resolveProbe(value: 0.2, step: 1)
        eng.restore(path: entryPath)
        let ok = eng.resolveProbe(value: 0.8, step: 1)
        XCTAssertNotEqual(low?.message, ok?.message, "low vs ok energy → different branches")
    }

    // MARK: Weighted / avoid-last-seen phrasing (0027)

    /// A fixed seed yields a fixed variant (deterministic — protects 0026 replay).
    func testPickVariantIsDeterministic() {
        let a = DialogueTreeEngine.pickVariant(count: 4, weights: [], seed: 12345, avoid: nil)
        let b = DialogueTreeEngine.pickVariant(count: 4, weights: [], seed: 12345, avoid: nil)
        XCTAssertEqual(a, b)
        XCTAssertTrue((0..<4).contains(a))
    }

    /// Weight biases the pick — a near-zero-weight variant is essentially never chosen.
    func testPickVariantRespectsWeights() {
        var heavyHits = 0
        for s in 0..<200 {
            let i = DialogueTreeEngine.pickVariant(count: 2, weights: [0.001, 999],
                                                   seed: UInt64(s) &* 2654435761, avoid: nil)
            if i == 1 { heavyHits += 1 }
        }
        XCTAssertGreaterThan(heavyHits, 190, "the heavily-weighted variant should dominate")
    }

    /// When the pick lands on the last-seen variant, it rotates off it (freshness).
    func testPickVariantAvoidsLastSeen() {
        for s in 0..<50 {
            let seed = UInt64(s) &* 40503
            let first = DialogueTreeEngine.pickVariant(count: 3, weights: [], seed: seed, avoid: nil)
            let second = DialogueTreeEngine.pickVariant(count: 3, weights: [], seed: seed, avoid: first)
            XCTAssertNotEqual(second, first, "avoid should never return the last-seen index")
        }
    }

    // MARK: New widgets (0027)

    /// Every new widget kind has a catalog probe, and each referenced module resolves.
    func testNewProbeWidgetsExist() {
        for id in ["emotion.wheel", "body.map", "wired.tired", "breath.three", "commit.sure"] {
            XCTAssertNotNil(ProbeCatalog.probe(id), "missing probe \(id)")
        }
        XCTAssertEqual(ProbeCatalog.probe("wired.tired")?.options, ["Wired", "Tired"])
    }

    /// Tree-only widgets (breath, commitment) never weave as random interludes.
    func testTreeOnlyWidgetsAreNotInterludes() {
        XCTAssertEqual(ProbeCatalog.probe("breath.three")?.interludeEligible, false)
        XCTAssertEqual(ProbeCatalog.probe("commit.sure")?.interludeEligible, false)
        let allPacks = Set(ProbeCatalog.packIds)
        let woven = ProbeScheduler.weave(recentSignals: [], hour: 23, optedPackIds: allPacks,
                                         spice: 2, seed: 7)
        XCTAssertFalse(woven.contains { !$0.interludeEligible },
                       "the scheduler must never weave a tree-only widget")
    }

    // MARK: Guards + includes (0027)

    /// The guard operators evaluate correctly; a missing signal passes (never hide).
    func testGuardContextComparisons() {
        let ctx = GuardContext(hour: 23, signals: ["energy": 0.2])
        XCTAssertTrue(ctx.passes(.init(signal: "hour", op: ">=", value: 22)))
        XCTAssertFalse(ctx.passes(.init(signal: "hour", op: "<", value: 22)))
        XCTAssertTrue(ctx.passes(.init(signal: "energy", op: "<", value: 0.4)))
        XCTAssertTrue(ctx.passes(.init(signal: "unknown", op: ">=", value: 1)))
    }

    /// The engine hides a guarded choice until its condition holds; with no context,
    /// every choice is offered (pure — protects tests / the dialogue-check).
    func testEngineAppliesHourGuard() {
        let tree = DialogueCatalog.tree(id: "generic.latenight")!
        let day = DialogueTreeEngine(tree: tree, seed: 1); day.guardContext = GuardContext(hour: 12)
        XCTAssertFalse(day.offeredChoiceLabels(at: "spent").contains { $0.contains("five minutes") })
        let night = DialogueTreeEngine(tree: tree, seed: 1); night.guardContext = GuardContext(hour: 23)
        XCTAssertTrue(night.offeredChoiceLabels(at: "spent").contains { $0.contains("five minutes") })
        XCTAssertEqual(DialogueTreeEngine(tree: tree, seed: 1).offeredChoiceLabels(at: "spent").count, 3)
    }

    /// A guarded node with no unguarded `deepen` floor is a structural issue.
    func testGuardedNodeWithoutDeepenIsFlagged() {
        let bad = DialogueNode(id: "n", prompts: ["p"], choices: [.init(label: "Night", next: "n")],
                               guards: ["choice:Night": .init(signal: "hour", op: ">=", value: 22)])
        let tree = DialogueTree(id: "t.bad", appKey: nil, canonicalKey: nil, lens: .generic,
                                entry: "n", nodes: ["n": bad])
        XCTAssertFalse(tree.issues().isEmpty)
    }

    /// The flagship late-night tree pulled its closer in from a shared scene (`include`).
    func testIncludeMergesSharedScene() {
        let tree = DialogueCatalog.tree(id: "generic.latenight")!
        XCTAssertNotNil(tree.node("close.reflect"), "close.reflect should be merged from close.windDown")
        XCTAssertTrue(tree.issues().isEmpty)
    }

    // MARK: App trees, research links + tone-lint (0028)

    /// The new bespoke app trees are picked for their (app, reason).
    @MainActor
    func testNewAppTreesAreSelected() {
        let cases = [("snapchat", "habit"), ("netflix", "break"), ("twitch", "lonely"),
                     ("linkedin", "anxious"), ("whatsapp", "checking"), ("pinterest", "seeking"),
                     ("discord", "connect")]
        for (app, reason) in cases {
            let tree = DialogueDirector.selectTree(appKey: app, canonicalKey: reason, recent: [], seed: 0)
            XCTAssertEqual(tree.appKey, app, "expected an app-specific \(app) tree for reason \(reason)")
        }
    }

    /// Research metadata loads onto the tree that declares it, and stays nil elsewhere.
    func testResearchMetadataIsLoaded() {
        let snap = DialogueCatalog.tree(id: "snapchat.streaks.connection")
        XCTAssertNotNil(snap?.research)
        XCTAssertTrue(snap?.research?.source.hasPrefix("http") ?? false)
        XCTAssertFalse(snap?.research?.mechanic.isEmpty ?? true)
        XCTAssertNil(DialogueCatalog.tree(id: "snapchat.bored.comparison")?.research,
                     "a plain feed tree carries no research block")
    }

    /// A messaging tree pulled its shared closer in from the checking.reciprocity scene.
    func testMessagingTreesShareCheckingScene() {
        for id in ["whatsapp.checking.autopilot", "imessage.checking.autopilot"] {
            let tree = DialogueCatalog.tree(id: id)
            XCTAssertNotNil(tree?.node("hit"), "\(id) should merge the shared 'hit' node")
            XCTAssertTrue(tree?.issues().isEmpty ?? false)
        }
    }

    /// The tone-lint fails the build on judgmental phrasing; `[tone-ok]` exempts a
    /// deliberate reframe.
    func testToneLintFlagsJudgment() {
        let judge = DialogueTree(id: "t.judge", appKey: nil, canonicalKey: nil, lens: .generic,
            entry: "n", nodes: ["n": DialogueNode(id: "n", prompts: ["You should just stop wasting time."])])
        XCTAssertTrue(DialogueCatalog.issues([judge]).contains { $0.contains("judgmental") })

        let ok = DialogueTree(id: "t.ok", appKey: nil, canonicalKey: nil, lens: .generic,
            entry: "n", nodes: ["n": DialogueNode(id: "n", prompts: ["You're not lazy — it's the design. [tone-ok]"])])
        XCTAssertFalse(DialogueCatalog.issues([ok]).contains { $0.contains("judgmental") },
                       "[tone-ok] should exempt a deliberate reframe")
    }

    /// The full catalog stays non-judgmental (guards the new copy).
    func testCatalogCopyIsNonJudgmental() {
        XCTAssertFalse(DialogueCatalog.issues().contains { $0.contains("judgmental") })
    }

    /// The scheduler honors spice (0 = none, cap at 2) and opt-in packs.
    func testSchedulerRespectsSpiceAndOptIn() {
        let allPacks = Set(ProbeCatalog.packIds)
        XCTAssertTrue(ProbeScheduler.weave(recentSignals: [], hour: 14, optedPackIds: allPacks, spice: 0, seed: 1).isEmpty)
        XCTAssertTrue(ProbeScheduler.weave(recentSignals: [], hour: 14, optedPackIds: [], spice: 2, seed: 1).isEmpty)
        XCTAssertEqual(ProbeScheduler.weave(recentSignals: [], hour: 14, optedPackIds: allPacks, spice: 1, seed: 1).count, 1)
        XCTAssertLessThanOrEqual(ProbeScheduler.weave(recentSignals: [], hour: 14, optedPackIds: allPacks, spice: 3, seed: 1).count, 2)
    }
}

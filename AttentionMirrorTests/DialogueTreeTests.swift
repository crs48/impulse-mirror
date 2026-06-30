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
        let tree = GenericReasonTrees.tired
        let entry = tree.node(tree.entry)
        XCTAssertEqual(entry?.probe, "energy.batt")
        XCTAssertFalse(entry?.valueRoutes.isEmpty ?? true)
        XCTAssertNotNil(ProbeCatalog.probe("energy.batt"))
    }

    /// A probe's captured value value-routes the engine to a different branch.
    func testProbeValueRoutesBranchTheTree() {
        let tree = GenericReasonTrees.tired   // entry "energyCheck" starts as `current`
        let low = DialogueTreeEngine(tree: tree, seed: 1).resolveProbe(value: 0.2, step: 1)
        XCTAssertTrue(low?.message.contains("Running low") ?? false, "low energy → lowEnergy branch")
        let ok = DialogueTreeEngine(tree: tree, seed: 1).resolveProbe(value: 0.8, step: 1)
        XCTAssertTrue(ok?.message.contains("tank") ?? false, "ok energy → okEnergy branch")
        // A skip (no value) falls back to the node's deepen — never a dead end.
        XCTAssertNotNil(DialogueTreeEngine(tree: tree, seed: 1).resolveProbe(value: nil, step: 1))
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

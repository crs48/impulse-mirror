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
}

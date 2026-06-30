// Standalone reachability + dangling-edge check for the dialogue trees (0024).
//
// The dialogue core (DialogueNode, the DSL, the trees, the catalog) is Foundation-
// only, so it compiles and runs without Xcode or a simulator — which makes this a
// fast, deterministic CI gate (see .github/workflows/dialogue-trees.yml). It runs
// the *same* `DialogueCatalog.issues()` analysis as `DialogueTreeTests` and exits
// non-zero if any tree has a dangling edge or an unreachable node.
//
// Run locally:
//   swiftc -O AttentionMirror/Chat/Dialogue/DialogueNode.swift \
//             AttentionMirror/Chat/Dialogue/DialogueBuilder.swift \
//             AttentionMirror/Chat/Dialogue/Trees/*.swift \
//             AttentionMirror/Chat/Dialogue/DialogueCatalog.swift \
//             AttentionMirror/Chat/Dialogue/DialogueMermaid.swift \
//             AttentionMirror/Probes/Probe.swift \
//             scripts/dialogue-check/main.swift -o /tmp/dialogue-check && /tmp/dialogue-check

import Foundation

let issues = DialogueCatalog.issues()
let nodeCount = DialogueCatalog.all.reduce(0) { $0 + $1.nodes.count }

if issues.isEmpty {
    print("✅ dialogue trees OK — \(DialogueCatalog.all.count) trees, \(nodeCount) nodes, no issues")
    exit(0)
} else {
    print("❌ dialogue trees FAILED — \(issues.count) issue(s):")
    issues.forEach { print("  - \($0)") }
    exit(1)
}

import Foundation

/// Render any dialogue tree as a Mermaid `stateDiagram-v2` so you can **see** the
/// tree (0024) — paste the output into any Mermaid renderer or an exploration doc.
/// Used by the DEBUG "print dialogue trees" action so nuanced trees stay legible.
extension DialogueTree {

    func mermaid() -> String {
        var lines = ["stateDiagram-v2", "    %% \(id)  [app: \(appKey ?? "any"), reason: \(canonicalKey ?? "any"), lens: \(lens.rawValue)]"]
        lines.append("    [*] --> \(entry)")
        for node in nodes.values.sorted(by: { $0.id < $1.id }) {
            for choice in node.choices {
                if let next = choice.next {
                    lines.append("    \(node.id) --> \(next): \(escape(choice.label))")
                } else {
                    lines.append("    \(node.id) --> [*]: \(escape(choice.label))")
                }
            }
            for route in node.routes {
                lines.append("    \(node.id) --> \(route.next): (typed: \(escape(route.keywords.prefix(2).joined(separator: "/"))))")
            }
            if let deepen = node.deepen {
                lines.append("    \(node.id) --> \(deepen): (go deeper)")
            }
            if node.isLeaf, node.choices.isEmpty {
                lines.append("    \(node.id) --> [*]")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\n", with: " ")
         .replacingOccurrences(of: ":", with: " ")
    }
}

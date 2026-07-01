// dialogue-export (0027) — a **one-shot** migration helper that dumps the current
// Swift-authored `DialogueCatalog.all` to `*.dialogue.yaml`, so the port to YAML is
// faithful by construction (no hand-transcription). After the YAML becomes the source
// of truth, this tool is dead weight — kept only as the record of how the port ran.
//
//   swiftc -O AttentionMirror/Chat/Dialogue/DialogueNode.swift \
//     AttentionMirror/Chat/Dialogue/DialogueBuilder.swift \
//     AttentionMirror/Chat/Dialogue/Trees/*.swift \
//     AttentionMirror/Chat/Dialogue/DialogueCatalog.swift \
//     AttentionMirror/Probes/Probe.swift scripts/dialogue-export/main.swift -o /tmp/dx
//   /tmp/dx <out-dir>

import Foundation

func yamlString(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

func emit(_ tree: DialogueTree) -> String {
    var out = "# \(tree.id) — reason: \(tree.canonicalKey ?? "any"), lens: \(tree.lens.rawValue)\n"
    out += "id: \(tree.id)\n"
    if let app = tree.appKey { out += "app: \(app)\n" }
    if let reason = tree.canonicalKey { out += "reason: \(reason)\n" }
    out += "lens: \(tree.lens.rawValue)\n"
    out += "entry: \(tree.entry)\n"
    out += "nodes:\n"
    // entry first, then the rest sorted — for human readability only.
    let ids = [tree.entry] + tree.nodes.keys.filter { $0 != tree.entry }.sorted()
    for id in ids {
        guard let n = tree.nodes[id] else { continue }
        out += "  \(id):\n"
        if n.prompts.count == 1 {
            out += "    say: \(yamlString(n.prompts[0]))\n"
        } else if !n.prompts.isEmpty {
            out += "    say:\n"
            for p in n.prompts { out += "      - \(yamlString(p))\n" }
        }
        if let probe = n.probe { out += "    module: \(probe)\n" }
        if !n.choices.isEmpty {
            out += "    choices:\n"
            for c in n.choices {
                let goTo = c.next.map { $0 } ?? "null"
                out += "      - { label: \(yamlString(c.label)), goTo: \(goTo) }\n"
            }
        }
        if !n.routes.isEmpty {
            out += "    routes:\n"
            for r in n.routes {
                let kws = r.keywords.map { yamlString($0) }.joined(separator: ", ")
                out += "      - { keywords: [\(kws)], goTo: \(r.next) }\n"
            }
        }
        if !n.valueRoutes.isEmpty {
            out += "    value_routes:\n"
            for v in n.valueRoutes {
                out += "      - { range: [\(fmt(v.lo)), \(fmt(v.hi))], goTo: \(v.next) }\n"
            }
        }
        if let d = n.deepen { out += "    deepen: \(d)\n" }
    }
    return out
}

func fmt(_ d: Double) -> String { d == d.rounded() ? String(format: "%.1f", d) : String(d) }

let args = Array(CommandLine.arguments.dropFirst())
guard let dir = args.first else { FileHandle.standardError.write("usage: dx <out-dir>\n".data(using: .utf8)!); exit(2) }
let fm = FileManager.default
try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
for tree in DialogueCatalog.all {
    let path = "\(dir)/\(tree.id).dialogue.yaml"
    try! emit(tree).write(toFile: path, atomically: true, encoding: .utf8)
}
print("wrote \(DialogueCatalog.all.count) yaml files to \(dir)")

// dialogue-gen (0027) — the choose-your-own-adventure **codegen** step.
//
// Reads the human-authored `*.dialogue.yaml` trees and emits `GeneratedTrees.swift`
// (compiled `DialogueTree` literals). Authoring lives in readable YAML — *all the copy
// in one place* — while the app ships the compiled, zero-dependency, type-checked
// graph. Foundation-only + the shared `YAMLLite` reader, so it builds and runs with
// `swiftc` alone (no Xcode, no packages) — same fast, deterministic CI lane as
// `dialogue-check` (see .github/workflows/dialogue-trees.yml).
//
//   swiftc -O AttentionMirror/Core/YAMLLite.swift scripts/dialogue-gen/main.swift -o /tmp/dialogue-gen
//   /tmp/dialogue-gen <trees-dir> <out-file>            # write GeneratedTrees.swift
//   /tmp/dialogue-gen --check <trees-dir> <out-file>    # fail if the committed file is stale

import Foundation

// MARK: intermediate model (mirrors DialogueNode/DialogueTree, string-only)

struct GNode {
    let id: String
    var prompts: [String] = []
    var promptWeights: [Double] = []
    var choices: [(label: String, next: String?)] = []
    var routes: [(keywords: [String], next: String)] = []
    var valueRoutes: [(lo: Double, hi: Double, next: String)] = []
    var deepen: String?
    var probe: String?
    var guards: [String: Guard] = [:]   // choiceLabel|routeKey → guard (0027 phase 3)
}
struct Guard { let signal: String; let op: String; let value: Double }
struct GTree {
    let id: String
    let app: String?
    let reason: String?
    let lens: String
    let entry: String
    var nodes: [GNode]
    var includes: [String] = []
    var research: (mechanic: String, move: String, source: String)? = nil   // 0028
}

// MARK: YAML → model

func string(_ v: YAMLValue?) -> String? {
    guard let v else { return nil }
    if case let .string(s) = v { return s }
    if case let .int(i) = v { return String(i) }
    if case .null = v { return nil }
    return nil
}

func mapSay(_ v: YAMLValue?) -> (prompts: [String], weights: [Double]) {
    guard let v else { return ([], []) }
    var prompts: [String] = [], weights: [Double] = []
    switch v {
    case .string(let s): prompts = [s]; weights = [1]
    case .array(let items):
        for item in items {
            if case let .string(s) = item { prompts.append(s); weights.append(1) }
            else if case .map = item, let t = string(item["text"]) {
                prompts.append(t); weights.append(item["weight"]?.double ?? 1)
            }
        }
    default: break
    }
    // Only keep weights if any is non-uniform (keeps generated output tidy).
    if weights.allSatisfy({ $0 == 1 }) { weights = [] }
    return (prompts, weights)
}

func parseGuard(_ v: YAMLValue?) -> Guard? {
    guard let v, case .map = v, let signal = string(v["signal"]) else { return nil }
    let op = string(v["op"]) ?? ">="
    let value = v["value"]?.double ?? 0
    return Guard(signal: signal, op: op, value: value)
}

func mapNode(id: String, _ v: YAMLValue) -> GNode {
    var n = GNode(id: id)
    let say = mapSay(v["say"])
    n.prompts = say.prompts; n.promptWeights = say.weights
    n.probe = string(v["module"])
    n.deepen = string(v["deepen"])
    if let choices = v["choices"]?.array {
        for c in choices {
            guard let label = string(c["label"]) else { continue }
            let next: String? = { if case .null? = c["goTo"] { return nil }; return string(c["goTo"]) }()
            n.choices.append((label, next))
            if let g = parseGuard(c["when"]) { n.guards["choice:\(label)"] = g }
        }
    }
    if let routes = v["routes"]?.array {
        for r in routes {
            let kws = (r["keywords"]?.array ?? []).compactMap { string($0)?.lowercased() }
            guard let next = string(r["goTo"]), !kws.isEmpty else { continue }
            n.routes.append((kws, next))
            if let g = parseGuard(r["when"]) { n.guards["route:\(next)"] = g }
        }
    }
    if let vrs = v["value_routes"]?.array {
        for vr in vrs {
            guard let range = vr["range"]?.array, range.count == 2,
                  let lo = range[0].double, let hi = range[1].double,
                  let next = string(vr["goTo"]) else { continue }
            n.valueRoutes.append((lo, hi, next))
        }
    }
    return n
}

func mapTree(_ v: YAMLValue, file: String) throws -> GTree {
    guard let id = string(v["id"]) else { throw Err("\(file): missing 'id'") }
    guard let nodesVal = v["nodes"], case .map = nodesVal else { throw Err("\(file): missing 'nodes'") }
    let nodeIds = nodesVal.mapKeys
    var nodes: [GNode] = []
    for nid in nodeIds { if let nv = nodesVal[nid] { nodes.append(mapNode(id: nid, nv)) } }
    let entry = string(v["entry"]) ?? nodeIds.first ?? ""
    let includes = (v["include"]?.array ?? []).compactMap { string($0) }
    var research: (mechanic: String, move: String, source: String)? = nil
    if let r = v["research"], case .map = r,
       let m = string(r["mechanic"]), let mv = string(r["move"]), let src = string(r["source"]) {
        research = (m, mv, src)
    }
    return GTree(id: id, app: string(v["app"]), reason: string(v["reason"]),
                 lens: string(v["lens"]) ?? "generic", entry: entry, nodes: nodes,
                 includes: includes, research: research)
}

struct Err: Error, CustomStringConvertible { let m: String; init(_ m: String) { self.m = m }; var description: String { m } }

// MARK: model → Swift source

func esc(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}
func swiftNext(_ s: String?) -> String { s.map { esc($0) } ?? "nil" }
func num(_ d: Double) -> String {
    d == d.rounded() ? String(format: "%.1f", d) : String(d)
}

func emitNode(_ n: GNode) -> String {
    let prompts = "[" + n.prompts.map(esc).joined(separator: ", ") + "]"
    let choices = n.choices.isEmpty ? "[]"
        : "[" + n.choices.map { ".init(label: \(esc($0.label)), next: \(swiftNext($0.next)))" }.joined(separator: ", ") + "]"
    let routes = n.routes.isEmpty ? "[]"
        : "[" + n.routes.map { r in
            ".init(keywords: [" + r.keywords.map(esc).joined(separator: ", ") + "], next: \(esc(r.next)))"
          }.joined(separator: ", ") + "]"
    let vroutes = n.valueRoutes.isEmpty ? "[]"
        : "[" + n.valueRoutes.map { ".init(lo: \(num($0.lo)), hi: \(num($0.hi)), next: \(esc($0.next)))" }.joined(separator: ", ") + "]"
    let weights = n.promptWeights.isEmpty ? "[]" : "[" + n.promptWeights.map(num).joined(separator: ", ") + "]"
    let guards = n.guards.isEmpty ? "[:]"
        : "[" + n.guards.sorted { $0.key < $1.key }.map { k, g in
            "\(esc(k)): .init(signal: \(esc(g.signal)), op: \(esc(g.op)), value: \(num(g.value)))"
          }.joined(separator: ", ") + "]"
    return """
                \(esc(n.id)): DialogueNode(id: \(esc(n.id)), prompts: \(prompts), choices: \(choices), routes: \(routes), deepen: \(swiftNext(n.deepen)), probe: \(swiftNext(n.probe)), valueRoutes: \(vroutes), promptWeights: \(weights), guards: \(guards))
    """
}

func emitTree(_ t: GTree) -> String {
    let varName = "tree_" + t.id.replacingOccurrences(of: ".", with: "_").replacingOccurrences(of: "-", with: "_")
    let nodes = t.nodes.sorted { $0.id < $1.id }.map(emitNode).joined(separator: ",\n")
    let research = t.research.map {
        ",\n            research: .init(mechanic: \(esc($0.mechanic)), move: \(esc($0.move)), source: \(esc($0.source)))"
    } ?? ""
    return """
        static let \(varName) = DialogueTree(
            id: \(esc(t.id)), appKey: \(swiftNext(t.app)), canonicalKey: \(swiftNext(t.reason)), lens: .\(t.lens),
            entry: \(esc(t.entry)),
            nodes: [
    \(nodes)
            ]\(research))
    """
}

func generate(_ trees: [GTree]) -> String {
    let sorted = trees.sorted { $0.id < $1.id }
    let list = sorted.map { "        tree_" + $0.id.replacingOccurrences(of: ".", with: "_").replacingOccurrences(of: "-", with: "_") }
        .joined(separator: ",\n")
    let defs = sorted.map(emitTree).joined(separator: "\n\n")
    return """
    // GENERATED by scripts/dialogue-gen from AttentionMirror/Chat/Dialogue/Trees/*.dialogue.yaml.
    // Do not edit by hand — edit the YAML and regenerate (0027).
    import Foundation

    enum GeneratedTrees {
        static let all: [DialogueTree] = [
    \(list)
        ]

    \(defs)
    }

    """
}

// MARK: driver

let args = Array(CommandLine.arguments.dropFirst())
var check = false
var positional: [String] = []
for a in args { if a == "--check" { check = true } else { positional.append(a) } }
guard positional.count == 2 else {
    FileHandle.standardError.write("usage: dialogue-gen [--check] <trees-dir> <out-file>\n".data(using: .utf8)!)
    exit(2)
}
let dir = positional[0], outFile = positional[1]

do {
    let fm = FileManager.default
    let entries = try fm.contentsOfDirectory(atPath: dir).sorted()
    // Shared scenes (`*.scene.yaml`) — reusable node sets a tree can `include` (0027).
    var scenes: [String: [GNode]] = [:]
    for f in entries where f.hasSuffix(".scene.yaml") {
        let yaml = try YAMLLite.parse(try String(contentsOfFile: "\(dir)/\(f)", encoding: .utf8))
        guard let sid = string(yaml["id"]), let nodesVal = yaml["nodes"], case .map = nodesVal else { continue }
        scenes[sid] = nodesVal.mapKeys.compactMap { nid in nodesVal[nid].map { mapNode(id: nid, $0) } }
    }
    let files = entries.filter { $0.hasSuffix(".dialogue.yaml") }
    guard !files.isEmpty else { throw Err("no *.dialogue.yaml files in \(dir)") }
    var trees: [GTree] = []
    for f in files {
        let text = try String(contentsOfFile: "\(dir)/\(f)", encoding: .utf8)
        let yaml = try YAMLLite.parse(text)
        trees.append(try mapTree(yaml, file: f))
    }
    // Resolve includes: merge each scene's nodes in (a tree's own nodes win on id).
    trees = try trees.map { t in
        var merged = t
        var have = Set(t.nodes.map(\.id))
        for sid in t.includes {
            guard let sceneNodes = scenes[sid] else { throw Err("\(t.id): include → unknown scene '\(sid)'") }
            for n in sceneNodes where !have.contains(n.id) { merged.nodes.append(n); have.insert(n.id) }
        }
        return merged
    }
    let generated = generate(trees)
    if check {
        let existing = (try? String(contentsOfFile: outFile, encoding: .utf8)) ?? ""
        if existing != generated {
            FileHandle.standardError.write("❌ \(outFile) is stale — run dialogue-gen and commit the result.\n".data(using: .utf8)!)
            exit(1)
        }
        print("✅ \(outFile) is up to date — \(trees.count) trees")
    } else {
        try generated.write(toFile: outFile, atomically: true, encoding: .utf8)
        print("✅ wrote \(outFile) — \(trees.count) trees, \(trees.reduce(0) { $0 + $1.nodes.count }) nodes")
    }
} catch {
    FileHandle.standardError.write("dialogue-gen failed: \(error)\n".data(using: .utf8)!)
    exit(1)
}

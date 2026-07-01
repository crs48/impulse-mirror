import Foundation

/// Loads `*.dialogue.yaml` into live `DialogueTree`s at runtime via the shared
/// `YAMLLite` reader (0027). The app proper runs the **compiled** `GeneratedTrees`;
/// this loader powers the DEBUG **Dialogue Playground**'s hot-reload (and is the seam
/// a future downloadable-pack loader — 0003 — would reuse). Mirrors the mapping in
/// `scripts/dialogue-gen`, so what you preview matches what gets generated.
enum DialogueYAML {

    /// Every `*.dialogue.yaml` in `dir`, parsed into trees (sorted by id), with any
    /// `*.scene.yaml` includes merged in.
    static func loadTrees(inDirectory dir: String) -> [DialogueTree] {
        let fm = FileManager.default
        let entries = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted()
        func yaml(_ f: String) -> YAMLValue? {
            guard let t = try? String(contentsOfFile: "\(dir)/\(f)", encoding: .utf8) else { return nil }
            return try? YAMLLite.parse(t)
        }
        // scenes
        var scenes: [String: [DialogueNode]] = [:]
        for f in entries where f.hasSuffix(".scene.yaml") {
            guard let y = yaml(f), let sid = y["id"]?.string, let nv = y["nodes"], case .map = nv else { continue }
            scenes[sid] = nv.mapKeys.compactMap { nid in nv[nid].map { node(id: nid, $0) } }
        }
        return entries.filter { $0.hasSuffix(".dialogue.yaml") }.compactMap { f in
            yaml(f).flatMap { tree(from: $0, scenes: scenes) }
        }.sorted { $0.id < $1.id }
    }

    static func tree(from v: YAMLValue, scenes: [String: [DialogueNode]] = [:]) -> DialogueTree? {
        guard let id = v["id"]?.string, let nodesVal = v["nodes"], case .map = nodesVal else { return nil }
        var nodes: [String: DialogueNode] = [:]
        for nid in nodesVal.mapKeys { if let nv = nodesVal[nid] { nodes[nid] = node(id: nid, nv) } }
        for sid in (v["include"]?.array ?? []).compactMap({ $0.string }) {
            for n in scenes[sid] ?? [] where nodes[n.id] == nil { nodes[n.id] = n }
        }
        let entry = v["entry"]?.string ?? nodesVal.mapKeys.first ?? ""
        let lens = DialogueTree.Lens(rawValue: v["lens"]?.string ?? "generic") ?? .generic
        var research: DialogueTree.Research? = nil
        if let r = v["research"], let m = r["mechanic"]?.string,
           let mv = r["move"]?.string, let src = r["source"]?.string {
            research = .init(mechanic: m, move: mv, source: src)
        }
        return DialogueTree(id: id, appKey: v["app"]?.string, canonicalKey: v["reason"]?.string,
                            lens: lens, entry: entry, nodes: nodes, research: research)
    }

    private static func node(id: String, _ v: YAMLValue) -> DialogueNode {
        var prompts: [String] = [], weights: [Double] = []
        if let s = v["say"]?.string { prompts = [s] }
        else if let arr = v["say"]?.array {
            for item in arr {
                if let s = item.string { prompts.append(s); weights.append(1) }
                else if let t = item["text"]?.string { prompts.append(t); weights.append(item["weight"]?.double ?? 1) }
            }
        }
        if weights.allSatisfy({ $0 == 1 }) { weights = [] }

        var choices: [DialogueNode.Choice] = []
        var guards: [String: DialogueNode.Guard] = [:]
        for c in v["choices"]?.array ?? [] {
            guard let label = c["label"]?.string else { continue }
            let next: String? = { if case .null? = c["goTo"] { return nil }; return c["goTo"]?.string }()
            choices.append(.init(label: label, next: next))
            if let g = guardValue(c["when"]) { guards["choice:\(label)"] = g }
        }
        var routes: [DialogueNode.Route] = []
        for r in v["routes"]?.array ?? [] {
            let kws = (r["keywords"]?.array ?? []).compactMap { $0.string?.lowercased() }
            guard let next = r["goTo"]?.string, !kws.isEmpty else { continue }
            routes.append(.init(keywords: kws, next: next))
            if let g = guardValue(r["when"]) { guards["route:\(next)"] = g }
        }
        var vroutes: [DialogueNode.ValueRoute] = []
        for vr in v["value_routes"]?.array ?? [] {
            guard let range = vr["range"]?.array, range.count == 2,
                  let lo = range[0].double, let hi = range[1].double, let next = vr["goTo"]?.string else { continue }
            vroutes.append(.init(lo: lo, hi: hi, next: next))
        }
        return DialogueNode(id: id, prompts: prompts, choices: choices, routes: routes,
                            deepen: v["deepen"]?.string, probe: v["module"]?.string,
                            valueRoutes: vroutes, promptWeights: weights, guards: guards)
    }

    private static func guardValue(_ v: YAMLValue?) -> DialogueNode.Guard? {
        guard let v, let signal = v["signal"]?.string else { return nil }
        return .init(signal: signal, op: v["op"]?.string ?? ">=", value: v["value"]?.double ?? 0)
    }
}

#if DEBUG
import SwiftUI

/// A DEBUG-only **Dialogue Playground** (0027) — browse every `*.dialogue.yaml` tree
/// and *walk* it interactively, live widgets and all, straight from the source files.
/// Edit a YAML line and the preview **hot-reloads** within a couple of seconds — no
/// rebuild — so authoring a journey is a tight loop. Reached from Settings → Developer.
/// Never ships: the whole file is `#if DEBUG`.
struct DialoguePlayground: View {
    /// The source Trees dir, derived from this file's build-time path (works on the
    /// simulator, which shares the Mac filesystem). Hot-reload reads straight from here.
    static var treesDir: String {
        let dir = (#filePath as NSString).deletingLastPathComponent   // …/Chat/Dialogue
        return dir + "/Trees"
    }

    @State private var trees: [DialogueTree] = []
    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        List {
            Section {
                Text("Editing a .dialogue.yaml file updates this list and any open walker within ~2s.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(trees, id: \.id) { tree in
                NavigationLink {
                    DialogueWalker(treeId: tree.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tree.id).font(.system(.subheadline, design: .rounded).weight(.medium))
                        Text("\(tree.appKey ?? "any app") · \(tree.canonicalKey ?? "any reason") · \(tree.lens.rawValue) · \(tree.nodes.count) nodes")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Dialogue Playground")
        .onAppear(perform: reload)
        .onReceive(tick) { _ in reload() }
    }

    private func reload() { trees = DialogueYAML.loadTrees(inDirectory: Self.treesDir) }
}

/// Walks one tree by hand: renders the current node's prompt, its choices as buttons,
/// and — for a `module:` node — the real inline widget. Reloads its tree from disk so
/// edits show live.
private struct DialogueWalker: View {
    let treeId: String

    @State private var tree: DialogueTree?
    @State private var currentId = ""
    @State private var trail: [String] = []
    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let tree, let node = tree.node(currentId) {
                    Text(node.prompts.first ?? "(no prompt)")
                        .font(.system(.body, design: .rounded))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

                    if let pid = node.probe, let probe = ProbeCatalog.probe(pid) {
                        ProbeCard(probe: probe,
                                  onAnswer: { answer in advanceProbe(node: node, value: answer.value) },
                                  onSkip: { advanceProbe(node: node, value: nil) })
                    } else {
                        ForEach(Array(node.choices.enumerated()), id: \.offset) { _, choice in
                            Button {
                                if let next = choice.next { go(next) } else { trail.append("· \(choice.label) → (ends)") }
                            } label: {
                                HStack {
                                    Text(choice.label)
                                    Spacer()
                                    Image(systemName: choice.next == nil ? "flag.checkered" : "chevron.right")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(12)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                        if let deepen = node.deepen {
                            Button("Go deeper →") { go(deepen) }
                                .font(.footnote).foregroundStyle(Color.accentColor)
                        }
                    }

                    if !trail.isEmpty {
                        Text("Path: " + trail.joined(separator: "  "))
                            .font(.caption2).foregroundStyle(.secondary).padding(.top, 8)
                    }
                } else {
                    Text("Tree '\(treeId)' not found").foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .navigationTitle(treeId)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Restart") { restart() } }
        .onAppear(perform: reload)
        .onReceive(tick) { _ in reload() }
    }

    private func reload() {
        let loaded = DialogueYAML.loadTrees(inDirectory: DialoguePlayground.treesDir)
            .first { $0.id == treeId }
        tree = loaded
        if currentId.isEmpty || loaded?.node(currentId) == nil { currentId = loaded?.entry ?? "" }
    }
    private func restart() { currentId = tree?.entry ?? ""; trail = [] }
    private func go(_ id: String) { trail.append("→ \(id)"); currentId = id }

    private func advanceProbe(node: DialogueNode, value: Double?) {
        if let v = value, let route = node.valueRoutes.first(where: { v >= $0.lo && v <= $0.hi }) {
            trail.append("→ [\(String(format: "%.1f", v))] \(route.next)"); currentId = route.next
        } else if let deepen = node.deepen {
            trail.append("→ \(deepen)"); currentId = deepen
        } else {
            trail.append("· (ends)")
        }
    }
}
#endif

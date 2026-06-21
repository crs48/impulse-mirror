import SwiftUI
import SwiftData

/// Install curated reason packs, export your reasons, or import a shared pack
/// (0003). Authoring is Pro (`canAuthor`). Everything stays on device — the
/// CloudKit gallery is deferred; this uses the share sheet as the primitive.
struct PacksView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Reason.sortOrder) private var reasons: [Reason]
    @State private var ent = Entitlements.shared
    @State private var importText = ""
    @State private var exportItem: PackExport?
    @State private var note = ""

    var body: some View {
        Form {
            if !ent.canAuthor {
                Section { Text("Reason packs are a Pro feature.").foregroundStyle(.secondary) }
            }

            Section("Curated packs") {
                ForEach(FirstPartyPacks.all) { pack in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(pack.title)
                            Text("\(pack.reasons.count) reasons").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Install") { install(pack) }
                            .buttonStyle(.bordered)
                            .disabled(!ent.canAuthor)
                    }
                }
            }

            Section {
                Button {
                    if let url = exportCurrent() { exportItem = PackExport(url: url) }
                    else { note = "Couldn't export right now." }
                } label: { Label("Export my reasons", systemImage: "square.and.arrow.up") }
            } header: {
                Text("Share")
            } footer: {
                Text("Exports your reason labels only — no logs, no personal data.")
            }

            Section("Import a pack") {
                TextEditor(text: $importText)
                    .frame(minHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(.separator)))
                Button("Import from pasted JSON") { importPasted() }
                    .disabled(!ent.canAuthor || importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Reason packs")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $exportItem) { item in
            ShareLink(item: item.url) { Label("Share pack JSON", systemImage: "doc.text") }
                .padding().presentationDetents([.medium])
        }
    }

    private func install(_ pack: ReasonPack) {
        let existing = Set(reasons.map { $0.label.lowercased() })
        var next = (reasons.map(\.sortOrder).max() ?? 0) + 1
        var added = 0
        for r in pack.reasons where !existing.contains(r.label.lowercased()) {
            ctx.insert(Reason(label: r.label, canonicalKey: r.canonical, sortOrder: next, isSeed: false))
            next += 1; added += 1
        }
        try? ctx.save()
        note = added == 0
            ? "Those reasons are already in your list."
            : "Installed \(added) new reason\(added == 1 ? "" : "s") from “\(pack.title)”."
    }

    private func exportCurrent() -> URL? {
        let pack = ReasonPack(
            id: "my-reasons",
            title: "My reasons",
            author: nil,
            reasons: reasons.map { PackReason(label: $0.label, canonical: $0.canonicalKey) }
        )
        guard let data = ReasonPackCoder.encode(pack) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("attention-mirror-pack.json")
        try? data.write(to: url)
        return url
    }

    private func importPasted() {
        guard var pack = ReasonPackCoder.decode(importText) else { note = "That doesn't look like a valid pack."; return }
        // Re-tag canonicals on-device for safety (0003).
        pack.reasons = pack.reasons.map {
            PackReason(label: $0.label, canonical: $0.canonical.isEmpty ? CanonicalTagger.tag($0.label) : $0.canonical)
        }
        install(pack)
        importText = ""
    }
}

private struct PackExport: Identifiable {
    let id = UUID()
    let url: URL
}

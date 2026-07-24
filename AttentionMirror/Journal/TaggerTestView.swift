import SwiftUI
import SwiftData

/// A read-only diagnostic (0037): how the embedding `CanonicalTagger` classifies your
/// existing journal entries. Deliberately minimal — **no `@Query`** (a manual, capped
/// fetch), so it also serves to isolate the "See all journal entries" freeze: if this
/// opens while the @Query-backed list hangs, the culprit is the query/list, not the
/// navigation push. Classification runs off the main thread.
struct TaggerTestView: View {
    @Environment(\.modelContext) private var ctx

    private struct Row: Identifiable, Sendable {
        let id: UUID
        let text: String
        let c: CanonicalTagger.Classification
    }

    @State private var rows: [Row] = []
    @State private var total = 0
    @State private var computing = true

    var body: some View {
        List {
            Section {
                Text("Read-only. \(total) entr\(total == 1 ? "y" : "ies") scanned. Keywords win first; embeddings only fill gaps, and only when the nearest bucket beats the runner-up by ≥ \(String(format: "%.2f", CanonicalTagger.minMargin)) (the Δ below).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if computing {
                HStack(spacing: 8) { ProgressView(); Text("Classifying…").foregroundStyle(.secondary) }
            } else if rows.isEmpty {
                Text("No entries to tag.").foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 6) {
                    Text(row.text).font(.callout).lineLimit(4)
                    HStack(spacing: 8) {
                        Text(row.c.key)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                        Text(row.c.via).font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        if let n = row.c.nearest, let d = row.c.distance {
                            let m = row.c.margin.map { " Δ\(String(format: "%.2f", $0))" } ?? ""
                            Text("\(n) · \(String(format: "%.2f", d))\(m)")
                                .font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .navigationTitle("Tag test")
        .inlineNavigationTitle()
        .task { await load() }
    }

    private func load() async {
        // Manual, capped fetch (newest 40, non-sensitive, with words) — no @Query.
        var desc = FetchDescriptor<Reach>(
            predicate: #Predicate { !$0.isSensitive && $0.reflection != nil },
            sortBy: [SortDescriptor(\.at, order: .reverse)])
        desc.fetchLimit = 40
        let fetched = (try? ctx.fetch(desc)) ?? []
        total = fetched.count
        let snapshot: [(id: UUID, text: String)] = fetched.compactMap { r in
            guard let t = r.reflection?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty
            else { return nil }
            return (r.id, t)
        }
        // Classify off-main so loading the embedding model + scoring never blocks the UI.
        let computed = await Task.detached(priority: .userInitiated) {
            snapshot.map { Row(id: $0.id, text: $0.text, c: CanonicalTagger.classify($0.text)) }
        }.value
        rows = computed
        computing = false
    }
}

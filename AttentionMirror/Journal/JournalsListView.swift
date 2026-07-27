import SwiftUI
import SwiftData

/// Browse your reflections (0012, recast 0045): the words you wrote or spoke before
/// opening an app. Each one lives on its `Reach`, so this is just the reaches that
/// carry text. Sensitive entries are gated behind Face ID (0002).
///
/// Uses a manual `FetchDescriptor` (not `@Query`): this screen is pushed from the
/// mirror, which already holds a live `@Query` on `Reach`, and two `@Query` observers
/// on the same model type across a parent/child push hangs on navigation (0037). A
/// one-shot fetch on appear (re-fetched after a delete) avoids it.
struct JournalsListView: View {
    @Environment(\.modelContext) private var ctx
    @State private var entries: [Reach] = []
    @State private var loaded = false
    @State private var unlocked = false

    private var hasSensitive: Bool { entries.contains { $0.isSensitive } }
    private var visible: [Reach] { entries.filter { unlocked || !$0.isSensitive } }

    var body: some View {
        List {
            if hasSensitive && !unlocked {
                Section {
                    Button("Unlock private entries") {
                        Task { unlocked = await BiometricLock.authenticate(reason: "View your private journal entries") }
                    }
                }
                .listRowBackground(Color.card)
            }
            if loaded && entries.isEmpty {
                ContentUnavailableView("No entries yet", systemImage: "text.book.closed",
                                       description: Text("Reflections you write or speak before opening an app show up here."))
            }
            ForEach(visible) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "text.alignleft")
                        Text(entry.at, format: .dateTime.month().day().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                        if entry.isSensitive { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                    }
                    Text(Self.preview(entry.reflection ?? "")).font(.callout).lineLimit(6)
                }
            }
            .onDelete(perform: delete)
            .listRowBackground(Color.card)
        }
        .warmScreen()
        .navigationTitle("Journal")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .compatTopBarTrailing) {
                NavigationLink { TaggerTestView() } label: { Text("Tag test") }
            }
        }
        .task { reload() }
    }

    /// One-shot fetch of reaches that carry words, newest first (no live @Query — see
    /// the type note).
    private func reload() {
        let desc = FetchDescriptor<Reach>(
            predicate: #Predicate { $0.reflection != nil },
            sortBy: [SortDescriptor(\.at, order: .reverse)])
        entries = (try? ctx.fetch(desc)) ?? []
        loaded = true
    }

    /// A bounded, single-glance preview of a reflection.
    private static func preview(_ text: String, max: Int = 280) -> String {
        guard text.count > max else { return text }
        return String(text.prefix(max)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// Deleting a journal entry clears the *words*, not the reach: the reach still
    /// happened and must keep counting (0045). Clearing `reflection` drops it from this
    /// list without touching the reach/open tallies.
    private func delete(_ offsets: IndexSet) {
        for i in offsets {
            let entry = visible[i]
            entry.reflection = nil
            entry.inputMethod = nil
        }
        ctx.saveRecordingFailure()
        reload()
    }
}

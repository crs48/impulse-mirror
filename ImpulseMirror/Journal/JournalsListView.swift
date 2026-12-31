import SwiftUI
import SwiftData

/// Browse your reflections (0012, recast 0045): the words you wrote or spoke before
/// opening an app. Each one lives on its `Reach`, so this is just the reaches that
/// carry text. Behind the flat app lock when it is on (0054).
///
/// Scoped to one app (0066): the mirror is the only door, and a mirror shows its
/// own entries. `target == nil` keeps the every-app list, which nothing in a
/// shipping build asks for any more.
///
/// Uses a manual `FetchDescriptor` (not `@Query`): this screen is pushed from the
/// mirror, which already holds a live `@Query` on `Reach`, and two `@Query` observers
/// on the same model type across a parent/child push hangs on navigation (0037). A
/// one-shot fetch on appear (re-fetched after a delete) avoids it — which is also
/// why scoping is a predicate change and not a new observer.
struct JournalsListView: View {
    var target: Target?

    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase
    @State private var entries: [Reach] = []
    @State private var loaded = false
    @State private var unlocked = false

    var body: some View {
        Group {
            if AppLock.shared.isActive && !unlocked {
                lockScreen
            } else {
                list
            }
        }
        .utilityGround()   // 0060 phase 4: the ground only; Form/List structure stays
        // Named for the app when it is one app's list (0066), so the screen says
        // which entries these are rather than implying every app's.
        .navigationTitle(target.map { "\($0.displayName) Journal" } ?? "Journal")
        .inlineNavigationTitle()
        .task { reload() }
        // Backgrounding re-locks (0054 review).
        .onChange(of: scenePhase) { _, phase in
            if AppLock.shouldRelock(on: phase) { unlocked = false }
            if phase == .active { reload() }   // a notification may have been answered (0094)
        }
        // The question comes up over this page as well, and its words belong here.
        .onChange(of: ReflectionRouter.shared.pending == nil) { _, isOver in
            if isOver { reload() }
        }
    }

    private var lockScreen: some View {
        ContentUnavailableView {
            Label("Private", systemImage: "lock.fill")
        } description: {
            Text("Your journal is locked. Unlock with \(BiometricLock.uiName) to view it.")
        } actions: {
            Button("Unlock") {
                Task { unlocked = await BiometricLock.authenticate(reason: "View your journal") }
            }
            .buttonStyle(.borderedProminent)
        }
        // No auto-auth on appear — see MirrorView.lockScreen (0054 review, pass 2).
    }

    private var list: some View {
        List {
            if loaded && entries.isEmpty {
                ContentUnavailableView("No entries yet", systemImage: "text.book.closed",
                                       description: Text(target.map {
                                           $0.isCustom ? CustomMirrorCopy.journalEmpty($0.displayName) :
                                           "Reflections you write or speak before opening \($0.displayName) show up here."
                                       } ?? "Reflections you write or speak before opening an app show up here."))
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "text.alignleft")
                        Text(entry.at, format: .dateTime.month().day().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(Self.preview(entry.reflection ?? "")).font(.callout).lineLimit(6)
                }
            }
            .onDelete(perform: delete)
        }
    }

    /// Reaches that carry words, newest first — every app's, or one app's.
    ///
    /// A static factory rather than an inline descriptor so the scoping rule is
    /// testable without standing up the view (`JournalScopeTests`): a `#Predicate`
    /// walking an optional relationship is exactly the shape that has translated
    /// badly before, and a reach with no `target` (an old web one) has to fall out
    /// of the scoped list rather than throw.
    /// Empty strings are excluded as well as nil, so this agrees with
    /// `MirrorView.recentWords` (which filters on `!isEmpty`). Otherwise a reach
    /// holding `""` would be an entry here and not a quote there, and an app
    /// whose only entries were empty would show a journal with nothing in it.
    static func entriesDescriptor(target: Target?) -> FetchDescriptor<Reach> {
        let sort = [SortDescriptor(\Reach.at, order: .reverse)]
        guard let targetId = target?.id else {
            return FetchDescriptor<Reach>(
                predicate: #Predicate { $0.reflection != nil && $0.reflection != "" },
                sortBy: sort)
        }
        return FetchDescriptor<Reach>(
            predicate: #Predicate {
                $0.reflection != nil && $0.reflection != "" && $0.target?.id == targetId
            },
            sortBy: sort)
    }

    /// One-shot fetch (no live @Query — see the type note).
    private func reload() {
        entries = (try? ctx.fetch(Self.entriesDescriptor(target: target))) ?? []
        loaded = true
    }

    /// A bounded, single-glance preview of a reflection.
    private static func preview(_ text: String, max: Int = 280) -> String {
        guard text.count > max else { return text }
        return String(text.prefix(max)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// Deleting a journal entry clears the *words*, not the reach: the reach still
    /// happened and must keep counting (0045). Clearing `reflection` drops it from
    /// this list without touching the reach counts.
    private func delete(_ offsets: IndexSet) {
        for i in offsets { JournalWords.clear(entries[i]) }
        ctx.saveRecordingFailure()
        reload()
    }
}

/// A recording can outlive its screen. Deleting an entry also discards any
/// transcripts still on their way to it, even if someone writes a new answer
/// on the same reach before those words arrive.
@MainActor
enum JournalWords {
    private static var pending: [UUID: Set<UUID>] = [:]

    static func clear(_ entry: Reach) {
        pending[entry.id] = nil
        entry.reflection = nil
        entry.inputMethod = nil
    }

    /// Track only in-flight work. Several recordings can belong to one reach.
    static func beginTranscript(for id: UUID) -> @MainActor () -> Bool {
        let token = UUID()
        pending[id, default: []].insert(token)
        return {
            let kept = pending[id]?.remove(token) != nil
            if pending[id]?.isEmpty == true { pending[id] = nil }
            return kept
        }
    }
}

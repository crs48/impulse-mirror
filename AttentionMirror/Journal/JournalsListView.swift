import SwiftUI
import SwiftData
import AVFoundation

/// Browse journal entries (0012): transcript/status, play audio, delete. Sensitive
/// entries are gated behind Face ID (0002).
///
/// Uses a manual `FetchDescriptor` (not `@Query`): this screen is pushed from the
/// mirror, which already holds a live `@Query` on `JournalEntry`, and two `@Query`
/// observers on the same model type across a parent/child push hangs on navigation
/// (0037). A one-shot fetch on appear (re-fetched after a delete) avoids it.
struct JournalsListView: View {
    @Environment(\.modelContext) private var ctx
    @State private var entries: [JournalEntry] = []
    @State private var loaded = false
    @State private var unlocked = false
    @State private var player: AVAudioPlayer?

    private var hasSensitive: Bool { entries.contains { $0.isSensitive } }
    private var visible: [JournalEntry] { entries.filter { unlocked || !$0.isSensitive } }

    var body: some View {
        List {
            if hasSensitive && !unlocked {
                Section {
                    Button("Unlock private entries") {
                        Task { unlocked = await BiometricLock.authenticate(reason: "View your private journal entries") }
                    }
                }
            }
            if loaded && entries.isEmpty {
                ContentUnavailableView("No entries yet", systemImage: "text.book.closed",
                                       description: Text("Tap “Say more” during a reflection to write or record."))
            }
            ForEach(visible) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: entry.kind == "audio" ? "waveform" : "text.alignleft")
                        Text(entry.createdAt, format: .dateTime.month().day().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                        if entry.isSensitive { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                        Spacer()
                        if entry.kind == "audio" {
                            Button { play(entry) } label: { Image(systemName: "play.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                    if let t = entry.transcript, !t.isEmpty {
                        Text(Self.preview(t)).font(.callout).lineLimit(6)
                    } else if entry.kind == "audio" {
                        Text(entry.transcriptStatus == "deferred" ? "Transcription unavailable for this language" : "Transcribing…")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete(perform: delete)
        }
        .navigationTitle("Journal")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .compatTopBarTrailing) {
                NavigationLink { TaggerTestView() } label: { Text("Tag test") }
            }
        }
        .task { reload() }
    }

    /// One-shot fetch, newest first (no live @Query — see the type note).
    private func reload() {
        let desc = FetchDescriptor<JournalEntry>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        entries = (try? ctx.fetch(desc)) ?? []
        loaded = true
    }

    /// A bounded, single-glance preview of a transcript.
    private static func preview(_ text: String, max: Int = 280) -> String {
        guard text.count > max else { return text }
        return String(text.prefix(max)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private func play(_ entry: JournalEntry) {
        guard let rel = entry.fileRelPath else { return }
        let url = JournalRecorder.url(forRelPath: rel)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }

    private func delete(_ offsets: IndexSet) {
        for i in offsets {
            let entry = visible[i]
            JournalStore.deleteFile(for: entry)
            ctx.delete(entry)
        }
        try? ctx.save()
        reload()
    }
}

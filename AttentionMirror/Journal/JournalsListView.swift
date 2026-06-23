import SwiftUI
import SwiftData
import AVFoundation

/// Browse journal entries (0012): transcript/status, play audio, delete.
struct JournalsListView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \JournalEntry.createdAt, order: .reverse) private var entries: [JournalEntry]
    @State private var player: AVAudioPlayer?

    var body: some View {
        List {
            if entries.isEmpty {
                ContentUnavailableView("No entries yet", systemImage: "text.book.closed",
                                       description: Text("Record a reflection (the mic) during an interception to add one."))
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: entry.kind == "audio" ? "waveform" : "text.alignleft")
                        Text(entry.createdAt, format: .dateTime.month().day().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if entry.kind == "audio" {
                            Button { play(entry) } label: { Image(systemName: "play.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                    if let t = entry.transcript, !t.isEmpty {
                        Text(t).font(.callout)
                    } else if entry.kind == "audio" {
                        Text(entry.transcriptStatus == "deferred" ? "Transcription unavailable for this language" : "Transcribing…")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete(perform: delete)
        }
        .navigationTitle("Journal")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func play(_ entry: JournalEntry) {
        guard let rel = entry.fileRelPath else { return }
        let url = JournalRecorder.url(forRelPath: rel)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }

    private func delete(_ offsets: IndexSet) {
        for i in offsets {
            let entry = entries[i]
            JournalStore.deleteFile(for: entry)
            ctx.delete(entry)
        }
        try? ctx.save()
    }
}

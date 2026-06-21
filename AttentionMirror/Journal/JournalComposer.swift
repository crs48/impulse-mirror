import SwiftUI
import SwiftData

/// Optional "Say more" composer (0012): text or audio. Captures on-device; audio
/// transcribes asynchronously. Inherits the target's sensitivity (0002). Video is
/// deferred.
struct JournalComposer: View {
    var target: Target?
    var onDone: () -> Void = {}

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0          // 0 text, 1 audio
    @State private var text = ""
    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var statusNote = ""

    private var isSensitive: Bool { target?.isSensitive ?? false }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Picker("Mode", selection: $mode) {
                    Text("Write").tag(0)
                    Text("Speak").tag(1)
                }
                .pickerStyle(.segmented)

                if mode == 0 {
                    TextEditor(text: $text)
                        .frame(minHeight: 160)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(.separator)))
                } else {
                    audioControls
                }

                Spacer()
                if !statusNote.isEmpty {
                    Text(statusNote).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("Say more")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { cancel() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveText() }.disabled(mode != 0 || text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private var audioControls: some View {
        VStack(spacing: 20) {
            Image(systemName: recorder.isRecording ? "waveform" : "mic.circle")
                .font(.system(size: 64))
                .foregroundStyle(recorder.isRecording ? .red : .primary)
                .symbolEffect(.pulse, isActive: recorder.isRecording)
            Button(recorder.isRecording ? "Stop & save" : "Record") {
                recorder.isRecording ? stopAudio() : startAudio()
            }
            .buttonStyle(.borderedProminent)
            Text("Audio stays on your device. We transcribe it on-device so you can search it later.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func startAudio() {
        Task {
            guard await recorder.requestPermission() else { statusNote = "Microphone access is needed to record."; return }
            do { recordingRel = try recorder.start() }
            catch { statusNote = "Couldn't start recording." }
        }
    }

    private func stopAudio() {
        let duration = recorder.stop()
        guard let rel = recordingRel else { return }
        let entry = JournalEntry(kind: "audio", fileRelPath: rel, durationSec: duration,
                                 isSensitive: isSensitive)
        ctx.insert(entry)
        try? ctx.save()
        transcribe(entry, rel: rel)
        onDone(); dismiss()
    }

    private func saveText() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let entry = JournalEntry(kind: "text", transcript: body, isSensitive: isSensitive)
        ctx.insert(entry)
        try? ctx.save()
        onDone(); dismiss()
    }

    private func transcribe(_ entry: JournalEntry, rel: String) {
        let id = entry.id
        entry.transcriptStatus = "transcribing"
        Task.detached {
            let url = JournalRecorder.url(forRelPath: rel)
            let text = await Transcriber.transcribe(url)
            await MainActor.run {
                let ctx = AppDatabase.shared.context
                var d = FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == id }); d.fetchLimit = 1
                if let e = try? ctx.fetch(d).first {
                    e.transcript = text
                    e.transcriptStatus = text == nil ? "deferred" : "done"
                    try? ctx.save()
                }
            }
        }
    }

    private func cancel() {
        if recorder.isRecording { _ = recorder.stop() }
        dismiss()
    }
}

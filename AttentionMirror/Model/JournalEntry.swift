import Foundation
import SwiftData

/// An optional reflective journal entry (0012) — text or audio, captured and
/// transcribed entirely on-device. References media by path (never embeds the
/// blob). Inherits the target's sensitivity gate (0002).
@Model
final class JournalEntry {
    @Attribute(.unique) var id: UUID
    var attemptId: UUID?
    var kind: String                 // "text" | "audio"
    var fileRelPath: String?         // relative to the journal dir; nil for text
    var transcript: String?
    var transcriptStatus: String     // "done" | "pending" | "transcribing" | "deferred"
    var durationSec: Double
    var isSensitive: Bool
    var createdAt: Date

    init(kind: String,
         fileRelPath: String? = nil,
         transcript: String? = nil,
         durationSec: Double = 0,
         isSensitive: Bool = false,
         attemptId: UUID? = nil) {
        self.id = UUID()
        self.kind = kind
        self.fileRelPath = fileRelPath
        self.transcript = transcript
        self.transcriptStatus = kind == "text" ? "done" : "pending"
        self.durationSec = durationSec
        self.isSensitive = isSensitive
        self.attemptId = attemptId
        self.createdAt = Date()
    }
}

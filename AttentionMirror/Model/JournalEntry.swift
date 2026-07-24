import Foundation
import SwiftData

/// An optional reflective journal entry (0012) — text or audio, captured and
/// transcribed entirely on-device. References media by path (never embeds the
/// blob). Inherits the target's sensitivity gate (0002).
@Model
final class JournalEntry {
    @Attribute(.unique) var id: UUID
    var attemptId: UUID?
    var kind: String                 // "text" | "audio" — whether an audio file is attached
    /// How the *words* were produced (distinct from `kind`, which only says whether a
    /// recording is attached): typed, spoken-and-transcribed, or a mix of both. Kept so
    /// we can later analyze whether the two paths surface different kinds of reflection.
    /// Defaulted so the migration is additive; legacy rows read `InputMethod.unknown`.
    var inputMethod: String = InputMethod.unknown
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
         inputMethod: String = InputMethod.unknown,
         attemptId: UUID? = nil) {
        self.id = UUID()
        self.kind = kind
        self.fileRelPath = fileRelPath
        self.transcript = transcript
        self.transcriptStatus = kind == "text" ? "done" : "pending"
        self.durationSec = durationSec
        self.isSensitive = isSensitive
        self.inputMethod = inputMethod
        self.attemptId = attemptId
        self.createdAt = Date()
    }
}

/// `JournalEntry.inputMethod` — provenance of the words, for later analysis.
enum InputMethod {
    static let typed = "typed"       // keyboard only (incl. tapping a starter pill)
    static let spoken = "spoken"     // recorded + transcribed, no manual edits
    static let mixed = "mixed"       // both: typed and spoken contributed
    static let unknown = "unknown"   // legacy / other surfaces that don't track it
}

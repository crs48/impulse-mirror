import Foundation
import SwiftData

/// One turn in the per-app reflection conversation (0018). The chat is a capture +
/// presentation layer over the existing record, not a new source of truth: a
/// `user` reason turn carries the canonical tag the terminal `Attempt` uses, and a
/// `voice` turn references the same encrypted audio file as its `JournalEntry`.
/// Persisted per `Target` so the thread reads like a diary you can scroll back.
@Model
final class ChatMessage {
    @Attribute(.unique) var id: UUID
    var targetId: UUID
    var attemptId: UUID?            // set when the turn resolves into a logged Attempt
    var role: String               // ChatRole
    var kind: String               // ChatKind
    var text: String
    var audioRelPath: String?      // nil unless voice; reuses the JournalRecorder dir
    var transcriptStatus: String   // "done" | "transcribing" | "deferred"
    var actionKey: String?         // reserved for action turns; "probe:<id>" on a probe answer (0025)
    var value: Double?             // 0025 — a probe answer's normalized value, for the inline meter
    var isSensitive: Bool          // inherits the target's gate (0002)
    var createdAt: Date

    init(targetId: UUID,
         role: String,
         kind: String,
         text: String,
         attemptId: UUID? = nil,
         audioRelPath: String? = nil,
         transcriptStatus: String = "done",
         actionKey: String? = nil,
         value: Double? = nil,
         isSensitive: Bool = false,
         createdAt: Date = Date()) {
        self.id = UUID()
        self.targetId = targetId
        self.role = role
        self.kind = kind
        self.text = text
        self.attemptId = attemptId
        self.audioRelPath = audioRelPath
        self.transcriptStatus = transcriptStatus
        self.actionKey = actionKey
        self.value = value
        self.isSensitive = isSensitive
        self.createdAt = createdAt
    }
}

/// Who sent the turn.
enum ChatRole {
    static let user = "user"
    static let assistant = "assistant"
    static let system = "system"
}

/// How a turn renders.
enum ChatKind {
    static let text = "text"           // a plain bubble
    static let voice = "voice"         // a user bubble transcribed from a held mic
    static let statsCard = "statsCard" // the assistant's "reached N× today" + sparkline
    static let probe = "probe"         // 0025 — a logged probe answer (labeled card + mini meter)
    static let action = "action"       // reserved
}

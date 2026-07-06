import Foundation
import SwiftData

/// One momentary-state data point (0025) — the corpus that probe modules build as
/// you reflect: mood, energy, hydration, hunger, socialization, body. Generalizes
/// `CheckInResponse` (0004): a flexible key/value log linked to the `Attempt` it was
/// captured in, so a later analysis layer can correlate *state* with *which app /
/// why / when*. **Skips are first-class data** (`status == "skipped"`).
@Model
final class StateSignal {
    @Attribute(.unique) var id: UUID
    var attemptId: UUID?          // linked when the session resolves into an Attempt
    var key: String               // "mood", "mood.valence", "energy", "hydration", "hunger", "social"…
    var value: Double?            // normalized 0…1 (or −1…1 for valence); nil if skipped / non-numeric
    var text: String?             // label / region / tag, when not purely numeric
    var kind: String              // ProbeKind.rawValue
    var packId: String
    var status: String            // "answered" | "skipped"
    var createdAt: Date

    init(attemptId: UUID?,
         key: String,
         value: Double? = nil,
         text: String? = nil,
         kind: String,
         packId: String,
         status: String = "answered",
         createdAt: Date = Date()) {
        self.id = UUID()
        self.attemptId = attemptId
        self.key = key
        self.value = value
        self.text = text
        self.kind = kind
        self.packId = packId
        self.status = status
        self.createdAt = createdAt
    }
}

enum SignalStatus {
    static let answered = "answered"
    static let skipped = "skipped"
}

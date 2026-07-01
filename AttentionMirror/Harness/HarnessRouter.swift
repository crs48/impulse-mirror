import Foundation
import Observation
import SwiftData

/// Drives the decompress screen from outside the view tree (0029) — the notification
/// delegate calls `present(sessionId:)` on tap, and the root view shows a cover bound
/// to `pending`. Mirrors `CheckInRouter`.
@MainActor
@Observable
final class HarnessRouter {
    static let shared = HarnessRouter()
    private init() {}

    var pending: PendingHarness?

    /// Tapped the pull-out (or "Come out"): stamp the fire time if we hadn't yet, and
    /// present the decompress screen.
    func present(sessionId: UUID) {
        guard let s = fetch(sessionId) else { return }
        if s.firedAt == nil { s.firedAt = Date(); try? AppDatabase.shared.context.save() }
        pending = PendingHarness(sessionId: s.id, targetId: s.targetId,
                                 targetName: s.targetName, plannedSeconds: s.plannedSeconds,
                                 snoozeCount: s.snoozeCount)
    }

    /// "+10 more" action button: re-arm without ever showing UI.
    func snooze(sessionId: UUID) {
        HarnessScheduler.snooze(sessionId: sessionId)
    }

    func clear() { pending = nil }

    // MARK: Resolutions (called from DecompressView)

    /// "Go back in" — dove back into the app after surfacing.
    func resolveWentBackIn(sessionId: UUID) { resolve(sessionId, HarnessOutcome.wentBackIn) }
    /// "I'm done" / "Set another" — came up for air and stayed out (a new harness, if
    /// any, is a separate session).
    func resolveDone(sessionId: UUID) { resolve(sessionId, HarnessOutcome.done) }

    private func resolve(_ sessionId: UUID, _ outcome: String) {
        guard let s = fetch(sessionId) else { return }
        s.outcome = outcome
        if s.firedAt == nil { s.firedAt = Date() }
        try? AppDatabase.shared.context.save()
        HarnessLiveActivity.end(sessionId: sessionId)
    }

    private func fetch(_ id: UUID) -> HarnessSession? {
        var d = FetchDescriptor<HarnessSession>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? AppDatabase.shared.context.fetch(d).first
    }
}

/// A snapshot of the session whose decompress screen is showing. Carries the display
/// fields so the view needs no fetch, plus the id for resolving the outcome.
struct PendingHarness: Identifiable, Equatable {
    let id = UUID()
    let sessionId: UUID
    let targetId: UUID
    let targetName: String
    let plannedSeconds: Int
    let snoozeCount: Int
}

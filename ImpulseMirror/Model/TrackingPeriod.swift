import Foundation
import SwiftData

/// A stretch of time when we were actually watching an app (0077).
///
/// A `Reach` proves we saw something. Nothing until now recorded the stretches
/// where we saw *nothing because nobody was looking*, so a zero on the mirror's
/// bars meant either "you did not reach for it" — the best finding this product
/// has — or "the mirror was removed that week", and no consumer could tell.
///
/// **Pause does not bound a period.** A paused app still records its reaches,
/// with `intercepted == false` (0067); those days are observed and silent,
/// which is a different fact that already has its own line on the mirror. Only
/// removal closes a window, which keeps the blind set small and exactly defined:
/// before the first period, and inside removal gaps.
///
/// **A period records intent, not proof.** It says tracking was ON, not that
/// the Shortcuts automation was working — an app tracked but never set up has a
/// window with nothing in it. That is a separate axis
/// (`AutomationVerification.hasFired`), and folding the two together would
/// trade one false confidence for another.
///
/// Sync rules (0065): no `.unique`, every attribute defaulted or optional, the
/// relationship optional with its inverse declared on `Target`, cascade rather
/// than `.deny`. Closing a window mutates `end`, which makes this the first
/// non-append-only row in the store; two devices that both close it write
/// near-identical timestamps, so last-writer-wins is harmless.
@Model
final class TrackingPeriod {
    var id: UUID = UUID()
    /// When tracking started, or restarted after a removal.
    var start: Date = Date()
    /// `nil` while the window is open. Set when the mirror is removed.
    var end: Date?
    var target: Target?

    init(start: Date = Date(), end: Date? = nil, target: Target? = nil) {
        self.id = UUID()
        self.start = start
        self.end = end
        self.target = target
    }

    /// Half-open on purpose: the instant a window closes belongs to nobody, so
    /// a removal and an immediate re-add cannot both claim it.
    func covers(_ date: Date) -> Bool {
        date >= start && (end.map { date < $0 } ?? true)
    }
}

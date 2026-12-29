import Foundation
import SwiftData

/// "I'm reaching for it" (0094): the tap that stands in for an automation on a
/// mirror the person named themself. It is a reach like any other, counted by
/// the ordinary rule through `Surface.byHand`, and like any other it is one
/// reach however many times it starts inside the repeat window.
///
/// Two screens offer it, the mirror's own page and the home row's long-press
/// menu, so starting one is written once, here.
@MainActor
enum ByHandReach {

    /// `now` and `ctx` are for tests.
    static func begin(targetId: UUID, now: Date = Date(), in ctx: ModelContext? = nil) {
        let ctx = ctx ?? AppDatabase.shared.context
        // Looked for first, because the next line arms the window again.
        let reach = reachUnderway(targetId, now: now, in: ctx)
        // A mirror like this can also be connected to an app. Opening that app
        // now is this same reach, so its automation has to find the window armed.
        RetriggerGuard.stamp(targetId, at: now)
        ReflectionRouter.shared.begin(targetId: targetId, startedAt: now,
                                      surface: Surface.byHand.rawValue,
                                      reachId: reach.map { rowToAskOn($0, in: ctx) })
    }

    /// The reach this tap is a part of, or nil when it is a new one. Tapping
    /// twice is one reach, and so is tapping just after the connected app opened
    /// and its automation counted it.
    ///
    /// An armed window does not say which reach armed it, so it is the newest
    /// one, and not an old one: ten minutes is for a question that stayed up
    /// while they thought about it, whose closing arms the window again.
    private static func reachUnderway(_ targetId: UUID, now: Date, in ctx: ModelContext) -> Reach? {
        guard !RetriggerGuard.shouldReflect(targetId, now: now) else { return nil }
        let since = now.addingTimeInterval(-10 * 60)
        let newestFirst = FetchDescriptor<Reach>(
            predicate: #Predicate { $0.target?.id == targetId && $0.at > since },
            sortBy: [SortDescriptor(\.at, order: .reverse)])
        return MirrorStats.reaches((try? ctx.fetch(newestFirst)) ?? []).first
    }

    /// The row the question writes on when it comes up again: the reach's own,
    /// until that has words.
    ///
    /// The screen opens empty and saves what is in its field, so asked again
    /// there it would wipe or replace them. A reach that has words gets a row
    /// beside it, at the same moment because it is the same reach, and that one
    /// counts for nothing.
    private static func rowToAskOn(_ reach: Reach, in ctx: ModelContext) -> UUID {
        var row = reach
        if reach.reflection == nil {
            reach.intercepted = true   // a Silent open was never asked about; this one is
        } else {
            row = Reach(target: reach.target, at: reach.at,
                        surface: Surface.manual.rawValue, intercepted: true)
            ctx.insert(row)
        }
        ctx.saveRecordingFailure()
        #if os(iOS)
        // Minimal may still have this very question in Notification Center, and
        // an answer to it there would replace the one given here.
        if let id = reach.target?.id { OpenReflectNotice.clearPending(targetId: id) }
        #endif
        return row.id
    }

    /// The person left with the question still up. We cannot open their app for
    /// them, so walking out is how they get to it, and the window armed at the
    /// tap may have run out while they were thinking. The screen's own buttons
    /// arm it for themselves.
    static func leftTheApp() {
        guard let pending = ReflectionRouter.shared.pending,
              pending.surface == Surface.byHand.rawValue,
              case .app(let id) = pending.kind else { return }
        RetriggerGuard.stamp(id)
    }
}

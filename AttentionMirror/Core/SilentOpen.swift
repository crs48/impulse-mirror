import Foundation
import SwiftData

/// Records the silent branches of the gate (0045). Every automation fire is a real
/// event; this turns the ones that slid through into rows:
///
/// - **`.cooldown`** — the app opened inside the window a prior reach left, so it's the
///   *resolution* of that reach: attach an `Open` to it. Recorded **only if** there's a
///   reach to attach to; a silent-in-window fire with none behind it is not recorded
///   (an unlinkable open isn't one we can attribute).
/// - **`.paused`** — the app opened while globally paused, no interception: a new
///   `Reach` (`intercepted == false`) carrying one coincident `Open`.
enum SilentOpen {
    @MainActor
    static func record(_ reason: InterceptionGate.Reason, targetId: UUID?, surface: String) {
        // A deliberate self-open we triggered (e.g. "Test return") fires the
        // automation but isn't a reach/open — swallow the one fire it provokes so it
        // can't mis-attach to an unrelated recent reach on the all-apps path.
        if SelfOpen.consumeIfActive() { return }

        let ctx = AppDatabase.shared.context
        switch reason {
        case .cooldown:
            guard let reach = recentReach(targetId: targetId, ctx: ctx) else { return }
            attachOpen(to: reach, ctx: ctx)
        case .paused:
            let target = targetId.flatMap { TargetStore.shared.target(id: $0) }
            let reach = Reach(target: target, at: Date(), surface: surface,
                              intercepted: false, isSensitive: target?.isSensitive ?? false)
            ctx.insert(reach)
            attachOpen(to: reach, ctx: ctx)
        }
        try? ctx.save()
    }

    @MainActor
    private static func attachOpen(to reach: Reach, ctx: ModelContext) {
        let open = Open(at: Date())
        open.reach = reach
        ctx.insert(open)
    }

    /// The most recent interception for this target within the re-trigger window — the
    /// reach this open resolves. nil target → the all-apps case (match any). Only
    /// interceptions arm the window, so we scope to `intercepted` reaches; a scoped
    /// query (not a blanket top-N) so a burst of opens can't push it out.
    @MainActor
    private static func recentReach(targetId: UUID?, ctx: ModelContext) -> Reach? {
        let cutoff = Date().addingTimeInterval(-RetriggerGuard.window)
        var d: FetchDescriptor<Reach>
        if let tid = targetId {
            d = FetchDescriptor<Reach>(
                predicate: #Predicate { $0.intercepted && $0.at >= cutoff && $0.target?.id == tid },
                sortBy: [SortDescriptor(\.at, order: .reverse)])
        } else {
            d = FetchDescriptor<Reach>(
                predicate: #Predicate { $0.intercepted && $0.at >= cutoff },
                sortBy: [SortDescriptor(\.at, order: .reverse)])
        }
        d.fetchLimit = 1
        return (try? ctx.fetch(d))?.first
    }
}

/// One-shot, cross-process guard for an app-launch **we** trigger (currently only
/// "Test return" while adding a custom app). The launch fires the automation, but it
/// isn't a reach — mark it, and `SilentOpen` swallows the single fire it provokes.
enum SelfOpen {
    private static let stamps = StampWindow(namespace: "selfOpen", window: RetriggerGuard.window)

    static func mark() { stamps.stampAny() }

    /// True (and disarmed) if a self-open is pending — one-shot, so a genuine open
    /// moments later isn't also swallowed.
    static func consumeIfActive() -> Bool {
        guard stamps.isWithin(nil) else { return false }
        stamps.clearAny()
        return true
    }
}

import Foundation
import SwiftData

/// A target app the user wants to reflect on before opening.
///
/// Every stored property is optional or defaulted, and `id` carries no
/// uniqueness constraint — the CloudKit admission requirements, adopted in
/// SchemaV3 (0065) ahead of any sync. The defaults belong to the schema, not
/// to callers: `init` still sets each one, so no row is written with a
/// placeholder. `id` is minted once here and **never reused or recycled** —
/// since 0091 the Shortcuts contract pins `catalogKey` instead, but pre-0091
/// bindings, grandfathered custom targets and mirrors a person named themself
/// (0094) all resolve by UUID string, so the UUID remains load-bearing.
@Model
final class Target {
    var id: UUID = UUID()
    var displayName: String = ""
    var urlScheme: String = ""     // e.g. "instagram://"
    var sfSymbol: String = "app.dashed"
    /// The frozen catalog token (`SchemeRegistry.Entry.key`) this target was created
    /// from — the Shortcuts-facing identity since 0091 (`TargetAppEntity.id`), so
    /// automations bind to "instagram", not to this row's UUID, and survive resets,
    /// reinstalls, and migrations. `nil` for anything the catalog does not list:
    /// mirrors a person named themself (0094) and grandfathered pre-0059 custom
    /// targets, which stay bound by UUID string. Backfilled from `urlScheme` by the
    /// V5 → V6 migration stage. Optional, so it stays CloudKit-legal (0065).
    var catalogKey: String?
    /// The 0006 monetization seam, kept deliberately (Ananta, post-0054): the
    /// entitlement desk (0043/0044) is real, tested, and parked, and this is
    /// the per-target half of that future gate. Not read by anything yet.
    var isPro: Bool = false
    /// Soft on/off for the tracked set (0016). Untracking hides the app from the
    /// picker + active stats but KEEPS the row and its reaches, so history is never
    /// lost and tracking can be turned back on. Defaulted so existing stores migrate.
    ///
    /// **Removal never deletes the row (0076).** `isTracked == false` makes this
    /// a *tombstone*, and the tombstone is load-bearing: a Shortcuts automation
    /// the user built during setup pins this UUID forever, and it goes on firing
    /// after a removal because we cannot delete it for them. Because the row is
    /// still here, `TargetAppQuery.entities(for:)` still resolves it, the
    /// interception seams see `isTracked == false` and return having shown and
    /// recorded nothing, and the automation is simply inert. Delete the row
    /// instead and every one of those fires resolves to `nil`, which the intent
    /// reads as "the App field was never set" and answers with the
    /// incomplete-setup screen — on every single app open. So: no delete path
    /// here, whatever a future "delete my history" feature does to the reaches.
    var isTracked: Bool = true
    var sortOrder: Int = 0
    /// When tracking started (restored 0054: "we need to know when we started
    /// tracking an app" — Ananta). Survives untrack/re-track. Renamed from
    /// `createdAt` so pipelines and analysis read it unambiguously; the
    /// original name maps V1 stores' values through the migration.
    @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
    /// How this mirror asks (0090) — the raw value of a `MirrorStyle`, read
    /// through `mirrorStyle` below. Optional, and **nil reads as `.screen`**,
    /// so every mirror written before this feature keeps the shipped
    /// behaviour with nothing to backfill.
    ///
    /// On the model rather than in `UserDefaults` beside the pause (0035),
    /// and the difference is the whole design: pause is temporary, device-
    /// local, and *should* die with the device, while a style is standing
    /// policy that must survive a restore and should sync when iCloud does
    /// (0065). The 0035 objection — no store fetch on the intent's hot path —
    /// stopped applying when 0076 put a `TargetStore` read there for the
    /// `isTracked` check: every seam already holds the row before it asks the
    /// gate anything.
    var style: String?
    /// macOS identity (0034): the Mac has no `instagram://`-style schemes — targets
    /// are matched by the activated app's bundle id (NSWorkspace). `nil` on iOS and
    /// for iOS-only targets; optional so existing stores migrate untouched.
    var bundleIdentifier: String?

    @Relationship(deleteRule: .cascade, inverse: \Reach.target)
    var reaches: [Reach] = []

    /// When we were watching this app (0077). Opened on track and re-track,
    /// closed on removal, untouched by pause. Without these a zero is
    /// ambiguous — see `TrackingPeriod`.
    @Relationship(deleteRule: .cascade, inverse: \TrackingPeriod.target)
    var periods: [TrackingPeriod] = []

    /// We can only deep-link the user back when we know the app's URL scheme (0016).
    var canDeepLink: Bool { !urlScheme.isEmpty }

    /// A mirror the person named themself (0094): an app we have no address
    /// for, or not an app at all. All three tests are needed. A Mac target has
    /// no scheme either, and a custom target from before 0059 has its own.
    var isCustom: Bool {
        urlScheme.isEmpty && bundleIdentifier == nil && catalogKey == nil
    }

    /// The stored string, read as a style (0090). Unknown values degrade to
    /// the default rather than trapping — the `Reach.surfaceKind` rule: a
    /// store written by a build with a different vocabulary must still open.
    var mirrorStyle: MirrorStyle {
        get { style.flatMap(MirrorStyle.init(rawValue:)) ?? .default }
        set { style = newValue.rawValue }
    }

    /// UserDefaults housekeeping for a target leaving the tracked set (0054):
    /// its cooldown stamp, automation-verified marker, per-app pause and screen
    /// cooldown (0094) would otherwise accumulate forever, one orphaned key per
    /// target ever tracked.
    static func pruneResidue(for id: UUID) {
        RetriggerGuard.forget(id)
        AutomationVerification.forget(targetId: id)
        TargetPause.forget(id)
        ScreenCooldownState.forget(id)
        // 0087 — the close side's residue: its cooldown stamp, and any
        // unanswered session question still sitting in Notification Center.
        CloseRetriggerGuard.forget(id)
        #if DEBUG && os(iOS)
        CloseReflectNotice.clearPending(targetId: id)
        #endif
        // 0090 — and the open question, for the same reason: a card left in
        // Notification Center for a removed mirror is still answerable, and
        // its reply would write words for a mirror the user has removed.
        #if os(iOS)
        OpenReflectNotice.clearPending(targetId: id)
        #endif
    }

    init(displayName: String,
         urlScheme: String,
         sfSymbol: String = "app.dashed",
         catalogKey: String? = nil,
         isPro: Bool = false,
         isTracked: Bool = true,
         sortOrder: Int = 0,
         bundleIdentifier: String? = nil,
         style: MirrorStyle = .default) {
        self.id = UUID()
        self.displayName = displayName
        self.urlScheme = urlScheme
        self.sfSymbol = sfSymbol
        self.catalogKey = catalogKey
        self.isPro = isPro
        self.isTracked = isTracked
        self.sortOrder = sortOrder
        self.trackedSince = Date()
        self.bundleIdentifier = bundleIdentifier
        self.style = style.rawValue
    }

    // MARK: Observation windows (0077)

    /// The window we are inside right now, if any.
    var openPeriod: TrackingPeriod? { periods.first { $0.end == nil } }

    /// Idempotent. Re-tracking an app that is somehow already open must not
    /// stack two windows, or every coverage test double-counts the overlap.
    func beginObserving(at now: Date = Date(), in ctx: ModelContext) {
        guard openPeriod == nil else { return }
        ctx.insert(TrackingPeriod(start: now, target: self))
    }

    /// Closes the open window, if there is one. Safe to call twice.
    func endObserving(at now: Date = Date()) {
        openPeriod?.end = now
    }

    /// Was this app under observation for the WHOLE of `interval`?
    ///
    /// The question `MirrorStats.weekOverWeek` has always wanted to ask, and
    /// has been approximating with "is the earliest reach old enough" — which
    /// answers a different question and gets it wrong in both directions.
    ///
    /// A store migrated from V3 always has at least one period, so the
    /// permissive fallback that used to be tempting here is not needed: no
    /// periods genuinely means never observed.
    func fullyObserved(_ interval: DateInterval) -> Bool {
        periods.contains { p in
            p.start <= interval.start && (p.end.map { $0 >= interval.end } ?? true)
        }
    }

    /// Were we watching at this instant?
    func observed(at date: Date) -> Bool {
        periods.contains { $0.covers(date) }
    }

    /// Were we watching at ANY point during this calendar day? What the
    /// mirror's bars ask.
    ///
    /// Overlap, not a probe at some chosen instant. Probing the day's midpoint
    /// made the day a window OPENED in read as unobserved whenever tracking
    /// began after midday — which hid the bar for a day that had reaches in it,
    /// so the chart came up empty while the headline above it counted those
    /// very reaches. The invariant worth protecting is that a day containing a
    /// reach can never be hidden, and only overlap gives that for free: a reach
    /// exists inside a window, so its day necessarily intersects one.
    func observed(on day: Date, calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return true }
        return observed(during: DateInterval(start: start, end: end))
    }

    /// The same overlap for a stretch that is not a day (0094): the Overview's
    /// bars are also hours and months.
    func observed(during interval: DateInterval) -> Bool {
        periods.contains { p in
            p.start < interval.end && (p.end.map { $0 > interval.start } ?? true)
        }
    }

    /// Could this reach have been recorded while we were watching?
    ///
    /// **Permissive on purpose.** A target with NO windows answers `true`, not
    /// `false`. Every production path that creates a target opens one
    /// (`MirrorCreation`) and the V4 migration backfills the rest, so an empty
    /// set means a target built some way we did not anticipate — a fixture, a
    /// future code path, a store repaired by hand. Answering `false` there
    /// would quietly erase that app from every weekly review it should appear
    /// in, and a missing record is not evidence that nobody was watching. The
    /// strict form is `observed(at:)`; use it only where a false negative costs
    /// nothing.
    func mayHaveBeenObserved(at date: Date) -> Bool {
        periods.isEmpty || observed(at: date)
    }

    /// Is this day earlier than the first moment we ever watched?
    ///
    /// Not the same absence as a removal gap, and the difference is the whole
    /// point: "we had not met yet" is not "you took the mirror away". Nil
    /// `firstObserved` (a target with no windows at all) counts as before,
    /// so such a target stays quiet rather than claiming a removal that never
    /// happened.
    func isBeforeTracking(_ day: Date, calendar: Calendar = .current) -> Bool {
        guard let first = firstObserved else { return true }
        return calendar.startOfDay(for: day) < calendar.startOfDay(for: first)
    }

    /// Was this stretch over before we ever watched? (0094) The day test above
    /// calls the whole first day observed, which is right for a day's bar and
    /// wrong for an hour's: a mirror added at noon has not been removed from
    /// that morning.
    func isBeforeTracking(_ interval: DateInterval) -> Bool {
        firstObserved.map { interval.end <= $0 } ?? true
    }

    /// The first moment we ever watched this app. Equal to `trackedSince` by
    /// construction — the invariant `MigrationTests` and `ObservationTests`
    /// both pin — and kept as a separate stored field because it answers a
    /// different question: how long this person has been paying attention to
    /// this app, which survives every removal, versus when we were actually
    /// watching.
    var firstObserved: Date? { periods.map(\.start).min() }
}

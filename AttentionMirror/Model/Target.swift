import Foundation
import SwiftData

/// A target app the user wants to reflect on before opening.
///
/// Every stored property is optional or defaulted, and `id` carries no
/// uniqueness constraint — the CloudKit admission requirements, adopted in
/// SchemaV3 (0065) ahead of any sync. The defaults belong to the schema, not
/// to callers: `init` still sets each one, so no row is written with a
/// placeholder. `id` in particular is minted once here and **never reused or
/// recycled** — Shortcuts automations pin it (`TargetAppEntity`), so a target's
/// UUID is a permanent public identifier.
@Model
final class Target {
    var id: UUID = UUID()
    var displayName: String = ""
    var urlScheme: String = ""     // e.g. "instagram://"
    var sfSymbol: String = "app.dashed"
    /// The 0006 monetization seam, kept deliberately (Ananta, post-0054): the
    /// entitlement desk (0043/0044) is real, tested, and parked, and this is
    /// the per-target half of that future gate. Not read by anything yet.
    var isPro: Bool = false
    /// Soft on/off for the tracked set (0016). Untracking hides the app from the
    /// picker + active stats but KEEPS the row and its reaches, so history is never
    /// lost and tracking can be turned back on. Defaulted so existing stores migrate.
    ///
    /// **Removal never deletes the row (0074).** `isTracked == false` makes this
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
    /// macOS identity (0034): the Mac has no `instagram://`-style schemes — targets
    /// are matched by the activated app's bundle id (NSWorkspace). `nil` on iOS and
    /// for iOS-only targets; optional so existing stores migrate untouched.
    var bundleIdentifier: String?

    @Relationship(deleteRule: .cascade, inverse: \Reach.target)
    var reaches: [Reach] = []

    /// We can only deep-link the user back when we know the app's URL scheme (0016).
    var canDeepLink: Bool { !urlScheme.isEmpty }

    /// UserDefaults housekeeping for a target leaving the tracked set (0054):
    /// its cooldown stamp, automation-verified marker and per-app pause would
    /// otherwise accumulate forever, one orphaned key per target ever tracked.
    static func pruneResidue(for id: UUID) {
        RetriggerGuard.forget(id)
        AutomationVerification.forget(targetId: id)
        TargetPause.forget(id)
    }

    init(displayName: String,
         urlScheme: String,
         sfSymbol: String = "app.dashed",
         isPro: Bool = false,
         isTracked: Bool = true,
         sortOrder: Int = 0,
         bundleIdentifier: String? = nil) {
        self.id = UUID()
        self.displayName = displayName
        self.urlScheme = urlScheme
        self.sfSymbol = sfSymbol
        self.isPro = isPro
        self.isTracked = isTracked
        self.sortOrder = sortOrder
        self.trackedSince = Date()
        self.bundleIdentifier = bundleIdentifier
    }
}

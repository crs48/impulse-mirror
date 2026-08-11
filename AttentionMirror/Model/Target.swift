import Foundation
import SwiftData

/// A target app the user wants to reflect on before opening.
///
/// Every stored property is optional or defaulted, and `id` carries no
/// uniqueness constraint — the CloudKit admission requirements, adopted in
/// SchemaV3 (0065) ahead of any sync. The defaults belong to the schema, not
/// to callers: `init` still sets each one, so no row is written with a
/// placeholder. `id` is minted once here and **never reused or recycled** —
/// since 0070 the Shortcuts contract pins `catalogKey` instead, but pre-0070
/// bindings and grandfathered custom targets still resolve by UUID string
/// (`TargetAppQuery`'s legacy branch), so the UUID remains load-bearing.
@Model
final class Target {
    var id: UUID = UUID()
    var displayName: String = ""
    var urlScheme: String = ""     // e.g. "instagram://"
    var sfSymbol: String = "app.dashed"
    /// The frozen catalog token (`SchemeRegistry.Entry.key`) this target was created
    /// from — the Shortcuts-facing identity since 0070 (`TargetAppEntity.id`), so
    /// automations bind to "instagram", not to this row's UUID, and survive resets,
    /// reinstalls, and migrations. `nil` for grandfathered pre-0059 custom targets,
    /// which stay bound by UUID string. Backfilled from `urlScheme` by the V3 → V4
    /// migration stage. Optional, so it stays CloudKit-legal (0065).
    var catalogKey: String?
    /// The 0006 monetization seam, kept deliberately (Ananta, post-0054): the
    /// entitlement desk (0043/0044) is real, tested, and parked, and this is
    /// the per-target half of that future gate. Not read by anything yet.
    var isPro: Bool = false
    /// Soft on/off for the tracked set (0016). Untracking hides the app from the
    /// picker + active stats but KEEPS the row and its reaches, so history is never
    /// lost and tracking can be turned back on. Defaulted so existing stores migrate.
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
         catalogKey: String? = nil,
         isPro: Bool = false,
         isTracked: Bool = true,
         sortOrder: Int = 0,
         bundleIdentifier: String? = nil) {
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
    }
}

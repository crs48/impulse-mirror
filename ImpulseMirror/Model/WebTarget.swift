import Foundation
import SwiftData

/// A website to reflect on (0002/0033): intercepted by the Safari extension's
/// content script and reflected on in the app. Nothing about browsing ever
/// leaves the device; web reaches are excluded from the corpus wholesale, and
/// the flat app lock (0054) gates the screens. Time-on-site was removed in 0054.
@Model
final class WebTarget {
    var id: UUID = UUID()
    var host: String = ""       // e.g. "reddit.com" (lowercased, no "www.")
    var displayName: String = ""
    /// When tracking started (restored 0054, same rationale as
    /// `Target.trackedSince`; same V1 name mapping).
    @Attribute(originalName: "createdAt") var trackedSince: Date = Date()

    /// `WebMatchScope.domain` (default) or `.page`. Defaulted so pre-0033
    /// stores migrate lightweight.
    var matchScope: String = WebMatchScope.domain
    /// The exact path a `.page` rule matches (empty for domain rules).
    var path: String = ""
    /// Soft on/off, mirroring `Target.isTracked` (0016): untracking stops
    /// interception (dropped from the published rules) but keeps history.
    var isTracked: Bool = true
    var sortOrder: Int = 0

    /// The inverse of `Reach.webTarget`, declared in SchemaV3 (0065) because
    /// CloudKit requires every relationship to have one. Behaviourally inert
    /// today: nothing in the app hard-deletes a web target — untracking is the
    /// soft `isTracked` flag, precisely so history survives — so the cascade
    /// rule has no path to fire on. Mirrors `Target.reaches`.
    @Relationship(deleteRule: .cascade, inverse: \Reach.webTarget)
    var reaches: [Reach] = []

    init(host: String,
         displayName: String,
         matchScope: String = WebMatchScope.domain,
         path: String = "",
         isTracked: Bool = true,
         sortOrder: Int = 0) {
        self.id = UUID()
        self.host = Self.normalizeHost(host)
        self.displayName = displayName
        self.trackedSince = Date()
        self.matchScope = matchScope
        self.path = path
        self.isTracked = isTracked
        self.sortOrder = sortOrder
    }

    /// Lowercased, `www.`-stripped — the same normalization the content script
    /// applies before matching, so rules and pages agree.
    static func normalizeHost(_ raw: String) -> String {
        var h = raw.lowercased()
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }
}

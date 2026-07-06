import Foundation
import SwiftData

/// How a `WebTarget` matches a visited URL (0033).
enum WebMatchScope {
    /// The whole domain: `reddit.com` matches every page on the host and any
    /// subdomain (`www.`, `old.`, …). The default capture choice.
    static let domain = "domain"
    /// One exact page: host **and** path must match (e.g. a single thread).
    static let page = "page"
}

/// A website to reflect on (0002/0033): intercepted by the Safari extension's
/// content script and reflected on in the app. The most private surface —
/// nothing leaves the device, and sensitive sites inherit the Face ID /
/// no-share gate (and are excluded from duration logging entirely).
@Model
final class WebTarget {
    @Attribute(.unique) var id: UUID
    var host: String            // e.g. "reddit.com" (lowercased, no "www.")
    var displayName: String
    var isSensitive: Bool
    var createdAt: Date

    /// `WebMatchScope.domain` (default) or `.page`. Defaulted so pre-0033
    /// stores migrate lightweight.
    var matchScope: String = WebMatchScope.domain
    /// The exact path a `.page` rule matches (empty for domain rules).
    var path: String = ""
    /// Soft on/off, mirroring `Target.isTracked` (0016): untracking stops
    /// interception (dropped from the published rules) but keeps history.
    var isTracked: Bool = true
    var sortOrder: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \WebVisit.webTarget)
    var visits: [WebVisit] = []

    init(host: String,
         displayName: String,
         isSensitive: Bool = false,
         matchScope: String = WebMatchScope.domain,
         path: String = "",
         isTracked: Bool = true,
         sortOrder: Int = 0) {
        self.id = UUID()
        self.host = Self.normalizeHost(host)
        self.displayName = displayName
        self.isSensitive = isSensitive
        self.createdAt = Date()
        self.matchScope = matchScope
        self.path = path
        self.isTracked = isTracked
        self.sortOrder = sortOrder
    }

    /// Lowercased, `www.`-stripped — the same normalization the content script
    /// applies before matching, so rules and visits agree.
    static func normalizeHost(_ raw: String) -> String {
        var h = raw.lowercased()
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }
}

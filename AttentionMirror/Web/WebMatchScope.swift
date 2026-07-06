import Foundation

/// How a web rule matches a visited URL (0033). A string enum-of-constants
/// (not a Swift enum) because the value crosses process and language
/// boundaries: SwiftData rows, the App Group rules array, and the content
/// script's JS all carry it verbatim.
///
/// Compiled into the app AND the extension targets (the Share sheet needs the
/// values without importing SwiftData).
enum WebMatchScope {
    /// The whole domain: `reddit.com` matches every page on the host and any
    /// subdomain (`www.`, `old.`, …). The default capture choice.
    static let domain = "domain"
    /// One exact page: host **and** path must match (e.g. a single thread).
    static let page = "page"
}

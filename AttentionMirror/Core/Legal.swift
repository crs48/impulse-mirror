import Foundation

/// The website's address, in exactly one place (0069).
///
/// Three URLs, not a base plus string math: `appending(path:)` on a hardcoded
/// base is one refactor away from a double slash, and there will never be
/// enough of these to warrant the indirection. When the domain moves, it moves
/// here and in `site/astro.config.mjs`, and nowhere else in the app.
///
/// Guideline 3.1.2 requires the Terms and Privacy links to be **in the
/// binary** — a paywall for an auto-renewable subscription without them is the
/// single most-cited subscription rejection — so `PaywallView` renders both,
/// and Settings links the site from the subscription section.
enum Legal {
    static let site = URL(string: "https://attentionmirror.app")!
    static let terms = URL(string: "https://attentionmirror.app/terms")!
    static let privacy = URL(string: "https://attentionmirror.app/privacy")!

    /// Apple's own subscription management page — where a subscriber lands on
    /// platforms without `manageSubscriptionsSheet` (the Mac build), and the
    /// address the paywall's cancellation copy refers to.
    static let manageSubscriptions =
        URL(string: "https://apps.apple.com/account/subscriptions")!
}

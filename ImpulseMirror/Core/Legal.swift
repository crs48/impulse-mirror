import Foundation

/// The website's address, in exactly one place (0069; slimmed by WP10 when
/// the subscription — and with it Apple's manage-subscriptions URL — was
/// deleted).
///
/// Three URLs, not a base plus string math: `appending(path:)` on a hardcoded
/// base is one refactor away from a double slash, and there will never be
/// enough of these to warrant the indirection. When the domain moves, it moves
/// here and in `site/astro.config.mjs`, and nowhere else in the app.
///
/// The strict in-binary Terms/Privacy link requirement (guideline 3.1.2) was
/// the auto-renewable subscription's; one-off consumables carry no such
/// mandate. The links stay linkable anyway — the terms and privacy pages are
/// the studies' legal surface, and the Settings About row and the funnel are
/// welcome to render them.
enum Legal {
    static let site = URL(string: "https://impulsemirror.com")!
    static let terms = URL(string: "https://impulsemirror.com/terms")!
    static let privacy = URL(string: "https://impulsemirror.com/privacy")!
}

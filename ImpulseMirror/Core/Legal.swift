import Foundation

/// The website's address, in exactly one place (0069).
///
/// Three URLs, not a base plus string math: `appending(path:)` on a hardcoded
/// base is one refactor away from a double slash, and there will never be
/// enough of these to warrant the indirection. When the domain moves, it moves
/// here and in `site/astro.config.mjs`, and nowhere else in the app.
///
/// `terms` and `privacy` have no reader in the app since the paywall went
/// (payments were removed 2026-09-16); they stay so the addresses live here
/// and nowhere else the day a screen links them again.
enum Legal {
    static let site = URL(string: "https://impulsemirror.com")!
    static let terms = URL(string: "https://impulsemirror.com/terms")!
    static let privacy = URL(string: "https://impulsemirror.com/privacy")!
}

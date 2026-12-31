import Foundation

/// "Request an app" (0065) — the pressure valve on the catalog ceiling.
///
/// A button under a search that found nothing you meant, which opens a
/// **prefilled email**. Since 0094 the person can also name a mirror for the app
/// themself, right beside this. Asking is still worth offering, because only an
/// app the catalog knows can be opened again afterwards.
///
/// **The app transmits nothing.** Like [`BugReport`](BugReport.swift), this
/// composes a `mailto:` and hands it to the user's own mail client; they read
/// it, can edit it, and send it themselves from their own address. That is the
/// whole privacy design, and it is why this feature needs no App Store
/// disclosure and no change to `privacy.md`'s "two things the app can send" —
/// there is no collection to disclose. An earlier draft POSTed to our desk and
/// was defensible only under Apple's optional-feedback-form carve-out, whose
/// conditions a future field could quietly break. A `mailto:` has no conditions
/// attached.
///
/// Because they email us, **we can reply** — which is why nothing here tries to
/// notify anybody in-app when a requested app ships. The reply channel comes
/// free with the medium.
enum AppRequest {
    /// A hard cap, so a stray paste cannot become a subject line. The mail
    /// draft is editable anyway, so this is a sanity bound rather than a
    /// validation rule: the user gets the last word in their own mail app.
    static let maxLength = 64

    /// Trim and bound. `nil` means there is nothing worth composing.
    static func normalize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...maxLength).contains(trimmed.count) ? trimmed : nil
    }

    /// The prefilled email. `nil` if the name is unusable or URL construction
    /// fails.
    ///
    /// The subject carries the app name so the support inbox is sortable
    /// without opening anything. The body carries the two facts that make a
    /// request actionable — which platform, which build — and nothing else: no
    /// identifier, no reflections, no list of the apps they track.
    @MainActor
    static func mailURL(for raw: String) -> URL? {
        guard let name = normalize(raw) else { return nil }
        let body = """
        Please add this app to Impulse Mirror:

        \(name)

        ---
        Filled in automatically. Edit or delete any of it before you send.

        - Platform: \(platform)
        - App version: \(BugReport.version())
        """
        var components = URLComponents(string: "mailto:\(BugReport.supportAddress)")
        // Encoded here rather than through `queryItems`, which leaves "+"
        // literal: it is legal in a query component, so URLComponents keeps it.
        // A mail client that form-decodes the mailto then reads it as a space,
        // and "Disney+" arrives as "Disney ", losing the one character that
        // distinguishes it. Plus signs are common in exactly the apps somebody
        // requests (Disney+, Paramount+, ESPN+, Apple TV+).
        components?.percentEncodedQueryItems = [
            URLQueryItem(name: "subject", value: encoded("App request: \(name)")),
            URLQueryItem(name: "body", value: encoded(body)),
        ]
        return components?.url
    }

    /// Percent-encode a mailto query value, `+` and `&` included.
    private static func encoded(_ value: String) -> String {
        let allowed = CharacterSet.urlQueryAllowed
            .subtracting(CharacterSet(charactersIn: "+&=?"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// The composer opened. Counted, never named — `AnalyticsEvent` carries no
    /// associated values by design, and the name is the user's.
    @MainActor
    static func didOpenComposer() {
        UsageAnalytics.shared.send(.appRequested)
    }

    /// `openURL` reported the draft could not be opened: no mail client on this
    /// device. Recorded so a dark path is visible in Diagnostics rather than
    /// presenting to the user as a button that does nothing.
    @MainActor
    static func recordNoMailClient() {
        FailureLog.shared.record(.appRequestFailed, detail: "no_mail_client")
    }

    static var platform: String {
        #if os(macOS)
        return "macOS"
        #else
        return "iOS"
        #endif
    }
}

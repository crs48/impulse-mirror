import Foundation

/// "Request an app" (0065) — the pressure valve on the catalog ceiling.
///
/// 0059 closed the custom-app door and left the ceiling deliberately silent;
/// 0061 raised it to 145 apps and re-declined a request surface. This reverses
/// both, at Ananta's instruction, and the justification changed with the
/// numbers: at 33 apps this was a pressure valve, at 145 it is a
/// **prioritisation instrument**. `SchemeRegistry.wishlist` holds ~76 apps
/// blocked on somebody finding a URL scheme by hand, and the count of requests
/// per name is what decides which of those hunts is worth an afternoon.
///
/// **The app transmits nothing.** Like [`BugReport`](BugReport.swift), this
/// composes a `mailto:` URL; the user's own mail client sends it, from their own
/// address, after they have read and can edit every word. That is not a detail
/// of the implementation, it is the whole privacy design:
///
/// - **Nothing to disclose to Apple.** No collection happens in the app, so
///   there is no privacy-label entry and no exemption to maintain. An earlier
///   version of this feature POSTed to our desk, which was defensible only
///   under Apple's optional-feedback-form carve-out — four conditions that hold
///   *while the sheet stays exactly one field wide*. A `mailto:` has no
///   conditions attached, which is why it is the stronger answer rather than
///   merely the cheaper one.
/// - **`privacy.md` stays at two things the app can send**, and its
///   "we never receive the words you write or speak in the app" sentence stays
///   literally true, because we do not receive them: the user sends them.
/// - **The prefilled text must never contain anything they would not want to
///   send.** `BugReport`'s rule, transferred unchanged. Here that is easy: an
///   app name they typed, the platform, and the app version.
///
/// What this costs, recorded honestly: we lose the per-app request *count* that
/// a server row gave us, which was the argument for prioritising one wishlist
/// scheme hunt over another. An inbox does not group itself. And `mailto:`
/// no-ops on a device with no mail client, which `submit` turns into a visible
/// failure rather than a dead tap.
enum AppRequest {
    /// Names already sent, so the same ask is never sent twice.
    ///
    /// On-device only and never transmitted. Load-bearing twice: it suppresses
    /// duplicate votes, and it is what `AppArrival` reads later to notice that
    /// a requested app has since joined the catalog.
    static let sentKey = "appRequest.sent"

    /// How many remembered names to keep. Well past what anyone will request,
    /// and bounded so the defaults entry cannot grow without limit.
    static let rememberedNames = 50

    static let maxLength = 64

    /// What we tell the user, decided entirely by **what we know about the
    /// app** — never by anything we know about the request.
    ///
    /// That split is the design. An earlier draft had a fourth case for "you
    /// already asked", which read as a reprimand aimed at the most engaged
    /// thing a user can do here. The latch still governs whether a POST goes
    /// out; it no longer governs what we say, so a repeat request for a
    /// wishlist app now gets the (more useful) wishlist answer.
    enum Outcome: Equatable {
        /// Already shipped, and the user reached us by a name we do list as an
        /// alias — rare, since search finds these directly.
        case inCatalog(name: String)
        /// We want it too and have not found a working link.
        case onWishlist(name: String)
        /// New to us — nothing more to say in-app, so the mail composer opens
        /// and its own send confirmation is the feedback.
        case received
        /// The composer could not be opened: no mail client on this device.
        /// Distinct from "we failed to send", because we never send.
        case noMailClient
    }

    /// Trim, bound, and screen the characters. `nil` means "do not send this".
    ///
    /// The allowed set is what real app names contain: letters, digits, spaces
    /// and a short list of punctuation (`Disney+`, `Chess.com`, `H&M`,
    /// `Yahoo! Finance`). Deliberately narrow — this is a name field, not a
    /// message box, and the narrowness is most of what stops an unauthenticated
    /// text column from becoming a place to store arbitrary content.
    static func normalize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...maxLength).contains(trimmed.count) else { return nil }
        let allowed = CharacterSet.alphanumerics
            .union(.whitespaces)
            .union(CharacterSet(charactersIn: "+.&'’!:-"))
        guard trimmed.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return trimmed
    }

    static func alreadySent(_ name: String, _ defaults: UserDefaults = .standard) -> Bool {
        sentNames(defaults).contains { AppNameMatch.normalize($0) == AppNameMatch.normalize(name) }
    }

    static func sentNames(_ defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: sentKey) ?? []
    }

    /// What we would say for this name, without sending anything.
    static func answer(for name: String) -> Outcome {
        if let hit = AppNameMatch.entry(for: name) { return .inCatalog(name: hit.name) }
        if let wish = AppNameMatch.wish(for: name) { return .onWishlist(name: wish.name) }
        return .received
    }

    /// The prefilled email for a request. `nil` only if URL construction fails.
    ///
    /// The subject carries the app name so the support inbox is sortable
    /// without opening anything. The body carries the two facts that make a
    /// request actionable — which platform, which build — and nothing else: no
    /// identifier, no reflections, no list of the apps they track.
    @MainActor
    static func mailURL(for name: String) -> URL? {
        let body = """
        Please add this app to Impulse Mirror:

        \(name)

        ---
        Filled in automatically. Edit or delete any of it before you send.

        - Platform: \(platform)
        - App version: \(BugReport.version())
        """
        var components = URLComponents(string: "mailto:\(BugReport.supportAddress)")
        components?.queryItems = [
            URLQueryItem(name: "subject", value: "App request: \(name)"),
            URLQueryItem(name: "body", value: body),
        ]
        return components?.url
    }

    /// Resolve a typed name to what we say and, when there is something to
    /// tell us, the mail draft to open.
    ///
    /// Returns `nil` only when the name fails `normalize` — a caller that
    /// disables its Send button until `normalize` succeeds will never see it.
    ///
    /// **Nothing is sent here.** The view opens the returned URL, and calls
    /// `didOpenComposer` once the system confirms it did.
    @MainActor
    static func resolve(_ raw: String) -> (outcome: Outcome, mail: URL?)? {
        guard let name = normalize(raw) else { return nil }
        let outcome = answer(for: name)
        // An app we already ship needs no email: the user has their answer, and
        // a request for something already in the catalog is noise in the inbox.
        if case .inCatalog = outcome { return (outcome, nil) }
        return (outcome, mailURL(for: name))
    }

    /// Record that the mail composer opened for this name.
    ///
    /// **Optimistic, and deliberately so.** We know the draft was handed to
    /// Mail; we cannot know the user pressed send. Latching on intent means the
    /// home-screen arrival notice may fire for somebody who abandoned the
    /// draft, which is harmless — it is good news about an app they
    /// demonstrably wanted — and it beats the alternative of never being able
    /// to tell a real requester their app arrived.
    @MainActor
    static func didOpenComposer(for raw: String, defaults: UserDefaults = .standard) {
        guard let name = normalize(raw) else { return }
        remember(name, defaults)
        UsageAnalytics.shared.send(.appRequested)   // the count, never the name
    }

    /// No mail client on this device: `openURL` reported the draft could not be
    /// opened. Recorded so a dark path is visible in Diagnostics rather than
    /// presenting as a button that does nothing.
    @MainActor
    static func recordNoMailClient() {
        FailureLog.shared.record(.appRequestFailed, detail: "no_mail_client")
    }

    /// Record a name as sent, keeping the list bounded.
    private static func remember(_ name: String, _ defaults: UserDefaults) {
        var names = sentNames(defaults)
        guard !names.contains(name) else { return }
        names.append(name)
        defaults.set(Array(names.suffix(rememberedNames)), forKey: sentKey)
    }

    /// Forget a name once its app has arrived and the user has been told.
    static func forget(_ name: String, _ defaults: UserDefaults = .standard) {
        let remaining = sentNames(defaults).filter {
            AppNameMatch.normalize($0) != AppNameMatch.normalize(name)
        }
        defaults.set(remaining, forKey: sentKey)
    }

    static var platform: String {
        #if os(macOS)
        return "macOS"
        #else
        return "iOS"
        #endif
    }

}

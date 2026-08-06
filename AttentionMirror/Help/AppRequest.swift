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
/// **This is the only thing a user types that reaches our server.** Everything
/// about this type exists to keep that sentence narrow and true:
///
/// - **One field.** No email, no name, no free-form note. Apple's privacy-label
///   exemption for optional feedback forms covers a free-form field and stops
///   covering it the moment we *ask* for a specific data type. Adding an email
///   field is what would put Contact Info on the App Store label, so it is not
///   an oversight that there isn't one.
/// - **Capped and charset-limited here, and again as a CHECK constraint in the
///   database.** Same bet as the corpus vocabularies: a property worth having
///   is a property worth enforcing twice.
/// - **No identifier, no auth header, no retry queue.** A dropped request is an
///   acceptable loss; a pseudonym is not.
/// - **The name is never logged.** It goes to the request body and nowhere
///   else — not to `Log`, not into `FailureLog`'s detail, not into an analytics
///   event (`AnalyticsEvent` structurally cannot carry it).
///
/// **Why this ships with no App Store privacy-label entry, and what would change
/// that.** Apple's App Privacy Details make optional feedback disclosure-free
/// when four things hold: the data is not used for tracking, not used for
/// advertising, collected infrequently and outside the app's primary function,
/// and provided by the user who affirmatively chooses to send it each time. All
/// four hold here. The same page then draws the line: *"if you ask a user to
/// input a specific data type into a text field, such as their name or email …
/// then you'll need to disclose the specific type of data."*
///
/// So the exemption survives exactly as long as this stays **one free-form
/// field**. Adding an optional email is the change that ends it — it would put
/// **Contact Info** on the label, realistically under *Data Linked to You*, a
/// category this app currently has nothing in at all, and it would bring a
/// lawful basis, a retention period, a deletion path and an email vendor with
/// it. That is a deliberate decision to take, not a field to add in passing.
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
        /// New to us.
        case received
        /// The POST did not land. Nothing was latched, so it can be retried.
        case failed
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

    /// Send one request, unless this device has already sent it.
    ///
    /// Returns `nil` only when the name fails `normalize` — a caller that
    /// disables its Send button until `normalize` succeeds will never see it.
    @MainActor
    @discardableResult
    static func submit(_ raw: String,
                       defaults: UserDefaults = .standard,
                       send: (Body) async throws -> Void = Self.post) async -> Outcome? {
        guard let name = normalize(raw) else { return nil }
        let outcome = answer(for: name)

        // Already asked from this device: say the same thing, send nothing. The
        // per-name count is the prioritisation signal and one keen user should
        // not be able to inflate it.
        guard !alreadySent(name, defaults) else { return outcome }

        do {
            try await send(Body(name: name, platform: platform, appVersion: BugReport.version()))
        } catch {
            // A status code or `transport`, never the error's description —
            // that can carry provider text and name a host.
            let code = (error as? ReviewError)?.telemetryCode ?? "transport"
            FailureLog.shared.record(.appRequestFailed, detail: code)
            return .failed
        }

        remember(name, defaults)
        UsageAnalytics.shared.send(.appRequested)   // the count, never the name
        return outcome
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

    struct Body: Encodable, Equatable {
        let schema = 1
        let name: String
        let platform: String
        let appVersion: String
    }

    /// The transport. No `Authorization`, no cookie, no custom header that
    /// could become an identifier by accident.
    ///
    /// Shares `ProvisionedKey.deskBaseURL` rather than declaring its own, which
    /// inherits that property's rule: a Release build is not steerable to
    /// another server by anything, including itself. The corpus host is
    /// deliberately not used — it is not running at launch, and pointing a
    /// shipping feature at a service we do not operate is a dead endpoint on
    /// day one.
    private static func post(_ body: Body) async throws {
        var req = URLRequest(url: ProvisionedKey.deskBaseURL.appendingPathComponent("v1/app-request"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        let (_, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else {
            throw ReviewError.upstream(status: status, message: "app-request")
        }
    }
}

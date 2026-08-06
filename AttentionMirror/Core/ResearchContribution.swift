import Foundation
import SwiftData

/// Submission of the weekly research tally (0052, stream 3).
///
/// **PARKED (0065).** The corpus is deferred for launch, and the park is
/// enforced *here*, at the sender: `submitIfConsented` returns immediately in a
/// release build, before it reads consent at all. That is deliberate. Consent is
/// a persisted `UserDefaults` value, so gating only the opt-in UI would leave a
/// device that was opted in under a debug build (or restored from a backup taken
/// while it was on) contributing forever, with no switch in the shipping UI to
/// withdraw. Not dead code: debug builds and tests exercise this end to end.
/// Un-parking means deleting the `#if !DEBUG` below *and* the `#if DEBUG` pair
/// in `DiagnosticsView`.
///
/// Fires from the Sunday close-out, once per week, only with explicit consent.
/// Deliberately austere:
/// - **No auth header and no device id.** A failed submission therefore cannot be
///   retried "for that device" without inventing the identifier we just refused.
///   A dropped week is an acceptable loss; a pseudonym is not.
/// - **Never blocks the review.** The user asked for a weekly review, not to
///   contribute to research; the contribution is strictly downstream of it.
/// - **`stopAndForget` is honest about its limits.** With no identifier there is
///   nothing server-side to delete, and the privacy policy says so in those words.
enum ResearchContribution {
    /// Which weeks have been contributed, so no week is ever counted twice.
    /// This is the *only* research state kept on device, it never leaves it, and
    /// `stopAndForget` clears it.
    ///
    /// Plural since 0055: it used to hold only the LAST week, which was correct
    /// while the app could only ever generate the most recent close. Now that a
    /// returning user's missed weeks are backfilled, an older week can be
    /// written after a newer one — and a single "last week" would let it POST a
    /// second time, putting two rows in the corpus for one week of one device.
    static let contributedWeeksKey = "research.contributedWeeks"

    /// How many weeks of memory to keep. Comfortably wider than the review
    /// backfill window, which is what decides how far back a week can be
    /// written at all.
    static let rememberedWeeks = 12

    /// The corpus endpoint. A distinct host from the entitlement desk so the two
    /// cannot share a request, a log line, or a TLS session.
    static var corpusBaseURL: URL {
        if let override = Bundle.main.infoDictionary?["CorpusBaseURL"] as? String,
           !override.trimmingCharacters(in: .whitespaces).isEmpty,
           let url = URL(string: override) {
            return url
        }
        return URL(string: "https://attention-mirror-corpus.up.railway.app")!
    }

    /// Build and send, if consented and not already sent for this week.
    ///
    /// Returns the payload that was sent, or `nil` — which the tests assert on, so
    /// "did not contribute" is a checkable outcome rather than an absence.
    @MainActor
    @discardableResult
    static func submitIfConsented(
        reaches: [Reach],
        week: String,
        consent: TelemetryConsent = .shared,
        defaults: UserDefaults = .standard,
        send: (ResearchPayload) async throws -> Void = Self.post
    ) async -> ResearchPayload? {
        // The park is on the WIRE, not just on the switch (0065, review fix).
        // Consent is a persisted value, so a container that was opted in under a
        // debug build — or restored from a backup taken while it was on — arrives
        // at a release build still saying yes, and the release UI has no way to
        // say no. Gating the sender is what makes "a release build never
        // contributes" a property of the code instead of an assumption about
        // which builds a device has seen.
        #if !DEBUG
        return nil
        #else
        guard consent.isEnabled(.research) else { return nil }
        guard !contributed(week, defaults) else { return nil }
        guard let payload = ResearchPayload.build(from: reaches, week: week) else {
            // Nothing eligible — a week entirely of web or journaling reaches. Latch
            // it anyway: re-deriving the same empty answer on every wake is waste.
            remember(week, defaults)
            return nil
        }

        do {
            try await send(payload)
            remember(week, defaults)
            Log.diagnostics.notice("research: contributed \(week, privacy: .public)")
            return payload
        } catch {
            // Not latched: the next wake source may try again. Recorded as a
            // status code, never the error's `description` — that carries
            // provider text and can name a host. See ReviewError.telemetryCode.
            let code = (error as? ReviewError)?.telemetryCode ?? "transport"
            FailureLog.shared.record(.contributeFailed, detail: code)
            return nil
        }
        #endif
    }

    /// Has this week already been sent (or settled as having nothing to send)?
    static func contributed(_ week: String, _ defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: contributedWeeksKey) ?? []).contains(week)
    }

    /// Record a week as settled from outside the send path — the upgrade sweep
    /// reads the pre-0055 singular key across with this.
    static func markContributed(_ week: String, _ defaults: UserDefaults = .standard) {
        remember(week, defaults)
    }

    /// Record a week as settled, keeping the list bounded.
    private static func remember(_ week: String, _ defaults: UserDefaults) {
        var weeks = defaults.stringArray(forKey: contributedWeeksKey) ?? []
        guard !weeks.contains(week) else { return }
        weeks.append(week)
        weeks.sort(by: >)                      // ISO weeks sort chronologically
        defaults.set(Array(weeks.prefix(rememberedWeeks)), forKey: contributedWeeksKey)
    }

    /// Withdrawal. There is no id to delete server-side **by design**, so the
    /// honest promise is "we stop, immediately and forever" — not "we erase".
    /// `privacy.md` says exactly this, in those words.
    static func stopAndForget(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: contributedWeeksKey)
        Log.diagnostics.notice("research: stopped")
    }

    /// The transport. No `Authorization`, no cookie, no custom header that could
    /// become an identifier by accident.
    private static func post(_ payload: ResearchPayload) async throws {
        var req = URLRequest(url: corpusBaseURL.appendingPathComponent("v1/contribute"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ReviewError.upstream(status: (resp as? HTTPURLResponse)?.statusCode ?? -1,
                                       message: "corpus")
        }
    }
}

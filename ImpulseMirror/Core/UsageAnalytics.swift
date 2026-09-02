import Foundation
#if canImport(TelemetryDeck)
import TelemetryDeck
#endif

/// The product stream (0052, stream 2): which parts of the app actually get used.
///
/// The whole safety property is in the type. `AnalyticsEvent` is a **closed enum
/// with no associated values**, so there is no parameter a caller could stuff a
/// reflection or an app name into. If a future event needs a dimension, it
/// becomes another case — a deliberate act, reviewable in a diff — not a
/// `[String: String]` that will eventually carry a reflection.
enum AnalyticsEvent: String, CaseIterable, Sendable {
    case onboardingCompleted   = "onboarding.completed"
    case firstTargetAdded      = "target.first_added"
    case reflectionCompleted   = "reflection.completed"
    case weeklyReviewOpened    = "review.opened"
    // 0056 — the outcome of a generation, not just of a tap. Before these, the
    // only review signal was `opened`, so a week generated and never opened was
    // invisible and a week that failed was indistinguishable from one that was
    // never due. Three cases rather than one with a dimension: `AnalyticsEvent`
    // is a closed enum with no associated values on purpose, and that property
    // is worth more than the tidiness of a parameter.
    case reviewGenerated       = "review.generated"
    case reviewFailed          = "review.failed"
    case reviewSkippedThin     = "review.skipped_thin"
    case weeklyReviewCardShared = "review.card_shared"
    case researchOptedIn       = "research.opted_in"
    case researchOptedOut      = "research.opted_out"
    // 0065 — a user asked for an app the catalog does not have. The count, not
    // the name: this enum carries no associated values by design, and the name
    // travels its own way (to the desk, then to a webhook) where it is governed
    // by the request feature's own disclosure rather than by telemetry consent.
    case appRequested          = "app.requested"
}

/// Sends `AnalyticsEvent` counts, gated on `.product` consent.
///
/// No custom user identifier is ever set: TelemetryDeck's own salted,
/// double-hashed default is the only identity involved, which is what keeps this
/// out of ATT territory and lets the App Store label read "not linked to you".
@MainActor
final class UsageAnalytics {
    static let shared = UsageAnalytics()
    private init() {}

    private var started = false

    /// From the Info.plist key `TelemetryDeckAppID` (`$(TELEMETRYDECK_APP_ID)`).
    /// Absent by default, so a fresh clone sends nothing.
    static var appID: String? {
        guard let raw = Bundle.main.infoDictionary?["TelemetryDeckAppID"] as? String
        else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    func startIfConsented() {
        guard !started,
              TelemetryConsent.shared.isEnabled(.product),
              let appID = Self.appID
        else { return }
        started = true
        #if canImport(TelemetryDeck)
        let config = TelemetryDeck.Config(appID: appID)
        // Never set `defaultUser`: no identifier of ours reaches the payload.
        config.defaultSignalPrefix = nil
        TelemetryDeck.initialize(config: config)
        Log.diagnostics.notice("usage analytics started")
        #endif
    }

    func setEnabled(_ on: Bool) {
        if on { startIfConsented() }
        else { started = false }   // send() re-checks consent, so this is sufficient
    }

    /// Send one event. Re-checks consent at every call site rather than trusting
    /// start-up state, so revoking consent takes effect immediately.
    func send(_ event: AnalyticsEvent) {
        guard TelemetryConsent.shared.isEnabled(.product), Self.appID != nil else { return }
        #if canImport(TelemetryDeck)
        // No parameters. See the type's doc comment — this is the point.
        TelemetryDeck.signal(event.rawValue)
        #endif
        Log.diagnostics.debug("analytics \(event.rawValue, privacy: .public)")
    }
}

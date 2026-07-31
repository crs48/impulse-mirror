import Foundation
#if canImport(Sentry)
import Sentry
#endif

/// The operational stream (0052, stream 1): crashes, hangs, and the closed
/// `FailureCode` vocabulary, off the device fast enough to fix.
///
/// Everything vendor-specific is confined to this file. The rest of the app calls
/// `CrashReporter.shared`, so the consent gate and the redaction rules are
/// testable — and swappable — without the SDK.
///
/// Three deliberate non-adoptions, each of which would otherwise leak the
/// product's entire privacy surface:
/// - **No session replay.** A recording of this UI is a recording of someone's
///   reflections. Sentry's replay integration is never enabled.
/// - **No PII.** `sendDefaultPii = false`, and `beforeSend` drops the fields that
///   carry user identity even when Sentry would happily attach them.
/// - **No breadcrumb capture of user input.** Automatic UI breadcrumbs record
///   view and control identifiers, which in this app can carry the user's words.
@MainActor
final class CrashReporter {
    static let shared = CrashReporter()
    private init() {}

    private var started = false

    /// The DSN, from the Info.plist key `SentryDSN` (wired to `$(SENTRY_DSN)` in
    /// project.yml, which resolves from the git-ignored `Signing.local.xcconfig`).
    /// **Absent by default**: with no DSN the reporter is inert, which is the
    /// correct behaviour for a fork or a fresh clone.
    ///
    /// Validated rather than merely non-empty, because of a trap that costs you a
    /// release to notice: **xcconfig treats `//` as a comment**, so a DSN written
    /// literally is silently truncated to `https:`. That is non-empty, so the old
    /// check passed it straight to `SentrySDK.start`, which rejects it — leaving
    /// an app that looks instrumented and reports nothing. A malformed DSN now
    /// no-ops loudly instead. (`Signing.local.xcconfig` uses `$(SLASH)` to avoid
    /// producing the literal `//` in the first place.)
    static var dsn: String? {
        guard let raw = Bundle.main.infoDictionary?["SentryDSN"] as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        guard isWellFormed(trimmed) else {
            Log.diagnostics.error(
                "SentryDSN is malformed — crash reporting stays off. If it looks truncated to \"https:\", xcconfig ate the // as a comment.")
            return nil
        }
        return trimmed
    }

    /// A Sentry DSN is `<scheme>://<publicKey>@<host>/<projectId>`.
    static func isWellFormed(_ dsn: String) -> Bool {
        guard let url = URLComponents(string: dsn),
              let scheme = url.scheme, scheme == "https" || scheme == "http",
              let user = url.user, !user.isEmpty,
              let host = url.host, host.contains("."),
              !url.path.isEmpty, url.path != "/"
        else { return false }
        return true
    }

    /// Start if — and only if — the user has not turned the operational stream
    /// off and a DSN is configured. Safe to call more than once.
    func startIfConsented() {
        guard !started,
              TelemetryConsent.shared.isEnabled(.operational),
              let dsn = Self.dsn
        else { return }
        started = true
        #if canImport(Sentry)
        SentrySDK.start { options in
            options.dsn = dsn
            options.releaseName = Self.release
            // Crashes and hangs — the two things the on-device MetricKit summary
            // can see but cannot tell us about in under a day.
            options.enableAppHangTracking = true
            options.enableCrashHandler = true
            // Everything below is a refusal, and each one matters.
            options.sendDefaultPii = false            // no IP, no device name
            options.enableAutoBreadcrumbTracking = false  // UI ids can carry user words
            options.enableAutoSessionTracking = false
            // The UI-capture refusals are the ones that would leak the most, and
            // they only exist on UIKit platforms — Sentry gates them behind
            // `(os(iOS) || os(tvOS) || os(visionOS)) && !SENTRY_NO_UI_FRAMEWORK`,
            // so referencing them unconditionally fails the Mac build. There is
            // nothing to turn off on macOS because the capture does not exist.
            #if os(iOS) || os(tvOS) || os(visionOS)
            options.enableUserInteractionTracing = false
            options.attachScreenshot = false          // a screenshot is a reflection
            options.attachViewHierarchy = false       // so is a view hierarchy
            #endif
            options.tracesSampleRate = 0
            options.beforeSend = { event in Self.scrub(event) }
            options.beforeBreadcrumb = { _ in nil }   // belt and braces
        }
        Log.diagnostics.notice("crash reporting started")
        #endif
    }

    /// Flip at runtime when the user changes their mind.
    ///
    /// Opting out calls `SentrySDK.close()`, which flushes and shuts the client
    /// down so no further event is delivered; opting back in starts a fresh one.
    /// Note for anyone tempted to reach for the client's `enabled` flag instead:
    /// `SentrySDK.currentHub()` is **internal** as of 9.x (it moved to
    /// `SentrySDKInternal`), so `close()` is the supported way to stop.
    func setEnabled(_ on: Bool) {
        #if canImport(Sentry)
        if on {
            startIfConsented()
        } else if started {
            SentrySDK.close()
            started = false
            Log.diagnostics.notice("crash reporting disabled")
        }
        #endif
        #if !canImport(Sentry)
        if !on { started = false }
        #endif
    }

    /// Route a ledger entry into the operational stream (0051 → 0052).
    ///
    /// `FailureCode` is a closed vocabulary and `detail` is already truncated and
    /// lint-tested, so this is the one message path in the app that is safe to
    /// transmit by construction — there is no interpolation of user content
    /// anywhere in it.
    func recordFailure(_ code: FailureCode, detail: String?) {
        guard TelemetryConsent.shared.isEnabled(.operational), Self.dsn != nil else { return }
        #if canImport(Sentry)
        // 0056 — the level comes from the code, not from every event being a
        // warning. An abandoned week is the one thing here worth an alert, and
        // it was previously indistinguishable from a retryable blip.
        let event = Event(level: code.severity == .error ? .error : .warning)
        // The code IS the message, so grouping is by failure kind, not by string.
        event.message = SentryMessage(formatted: code.rawValue)
        event.logger = "failure-ledger"
        event.tags = ["failure_code": code.rawValue]
        if let detail { event.extra = ["detail": detail] }
        SentrySDK.capture(event: event)
        #endif
    }

    static var release: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "attention-mirror@\(short)+\(build)"
    }
}

#if canImport(Sentry)
extension CrashReporter {
    /// The last line of defence. Sentry's own options cover the documented cases;
    /// this covers the ones a future SDK version might add, by *removing* rather
    /// than trusting a flag.
    nonisolated static func scrub(_ event: Event) -> Event? {
        event.user = nil                 // no id, no ip_address, no email
        event.serverName = nil           // a device name is often a person's name
        event.breadcrumbs = nil
        // Free-form context can accumulate anything; keep only the OS/device
        // shape we actually use to reproduce a crash.
        if var context = event.context {
            let keep = ["os", "device", "app", "runtime"]
            context = context.filter { keep.contains($0.key) }
            // Device names and identifiers are not needed to fix a crash.
            if var device = context["device"] {
                for k in ["name", "device_unique_identifier"] { device[k] = nil }
                context["device"] = device
            }
            event.context = context
        }
        return event
    }
}
#endif

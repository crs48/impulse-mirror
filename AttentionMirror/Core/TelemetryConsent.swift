import Foundation
import SwiftUI

/// The three telemetry scopes (0052). Separate because they are legally and
/// ethically different, not because separate toggles look thorough:
///
/// - `.operational` — crashes, hangs, and `FailureCode` values. No identifier, no
///   content, disclosed in onboarding, **opt-out**. Legitimate interest: an app
///   that silently breaks is not a product we can honestly ship.
/// - `.product` — counts of fixed, named events. No identifier, no free text,
///   **opt-out**.
/// - `.research` — the weekly tally: app + hour + reach counts. Even without a
///   reason dimension (dropped, 0045/0054), patterns of app use by hour can
///   border special-category inference, so it keeps the strictest treatment:
///   **explicit, unbundled, revocable** consent, **always off** until the user
///   asks for it.
enum TelemetryScope: String, CaseIterable, Sendable {
    case operational = "telemetry.operational"
    case product     = "telemetry.product"
    case research    = "telemetry.research"

    /// Streams 1–2 default on (disclosed, no identifier, no content). Stream 3
    /// never does — a pre-ticked Art. 9 box is not consent.
    var defaultsOn: Bool { self != .research }

    var title: String {
        switch self {
        case .operational: "Crash and error reports"
        case .product:     "Anonymous usage counts"
        case .research:    "Contribute to research"
        }
    }

    var blurb: String {
        switch self {
        case .operational:
            "When something breaks, send what broke and where — never what you wrote."
        case .product:
            "Count which screens get used, so we know what to improve. Fixed event names only."
        case .research:
            "Once a week, send an anonymous tally: which app, its category, which hour, how many reaches. Dating and news apps send only the category, never the app. No names, no identifier, nothing you typed or said."
        }
    }
}

/// Single source of truth for telemetry consent (0015 seam, widened by 0052).
///
/// The pre-0052 key `telemetry.shareCrashDiagnostics` is migrated into
/// `.operational` on first read, so a user who had already opted in is not
/// silently reset — and a user who had not is not silently opted in.
@MainActor
@Observable
final class TelemetryConsent {
    static let shared = TelemetryConsent()

    /// The 0015 key this replaces. Read once, then left alone.
    static let legacyKey = "telemetry.shareCrashDiagnostics"
    private static let migratedKey = "telemetry.migratedFrom0015"

    private var enabled: [TelemetryScope: Bool] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        migrateIfNeeded()
        for scope in TelemetryScope.allCases {
            // `object(forKey:)`, not `bool(forKey:)`: an untouched scope must fall
            // back to its *default*, and `bool` cannot tell "absent" from "false".
            enabled[scope] = defaults.object(forKey: scope.rawValue) as? Bool
                ?? scope.defaultsOn
        }
    }

    func isEnabled(_ scope: TelemetryScope) -> Bool {
        enabled[scope] ?? scope.defaultsOn
    }

    func set(_ scope: TelemetryScope, _ on: Bool) {
        guard enabled[scope] != on else { return }
        enabled[scope] = on
        defaults.set(on, forKey: scope.rawValue)
        Log.diagnostics.notice(
            "consent \(scope.rawValue, privacy: .public) = \(on, privacy: .public)")
        switch scope {
        case .operational: CrashReporter.shared.setEnabled(on)
        case .product:     UsageAnalytics.shared.setEnabled(on)
        case .research:    if !on { ResearchContribution.stopAndForget() }
        }
    }

    /// SwiftUI-friendly binding for a `Toggle`.
    func binding(_ scope: TelemetryScope) -> Binding<Bool> {
        Binding(get: { self.isEnabled(scope) }, set: { self.set(scope, $0) })
    }

    /// The 0015 → 0052 migration. `telemetry.shareCrashDiagnostics` gated
    /// *attaching* a crash summary to a hand-filed report; the nearest 0052
    /// equivalent is `.operational`. Only an explicit `true` carries over — an
    /// absent legacy key leaves `.operational` on its own default.
    private func migrateIfNeeded() {
        guard !defaults.bool(forKey: Self.migratedKey) else { return }
        defaults.set(true, forKey: Self.migratedKey)
        guard defaults.object(forKey: Self.legacyKey) as? Bool == true,
              defaults.object(forKey: TelemetryScope.operational.rawValue) == nil
        else { return }
        defaults.set(true, forKey: TelemetryScope.operational.rawValue)
    }
}

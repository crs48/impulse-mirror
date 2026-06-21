import Foundation

/// Single source of truth for telemetry consent (0015 seam).
///
/// Default is **off** — the brand promise is that the app sends nothing on its
/// own. This gates whether the PII-free crash summary that `CrashDiagnostics`
/// keeps on device (via MetricKit) is attached when the user reports a problem.
/// It is also the seam a future opt-in crash-reporting backend (Sentry Cocoa,
/// 0015 Phase 3+) would read, so call sites never change — mirrors how
/// `Entitlements` centralises Pro gating.
@MainActor
@Observable
final class TelemetryConsent {
    static let shared = TelemetryConsent()

    private let key = "telemetry.shareCrashDiagnostics"

    /// When true, the user has opted in to attach a PII-free crash summary to
    /// bug reports. Always false until the user flips it.
    var shareCrashDiagnostics: Bool {
        didSet { UserDefaults.standard.set(shareCrashDiagnostics, forKey: key) }
    }

    private init() {
        shareCrashDiagnostics = UserDefaults.standard.bool(forKey: key)
    }
}

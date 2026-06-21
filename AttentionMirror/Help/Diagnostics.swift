import UIKit

/// Self-diagnosis for "it's not working" (0014). The app already knows two
/// powerful facts — did the automation ever fire, and can we reopen the target —
/// which route most setup failures to a specific fix.
struct SetupDiagnosis {
    let everFired: Bool
    let canReopen: Bool
    let iosVersion: String

    @MainActor
    static func run(for target: Target) -> SetupDiagnosis {
        let scheme = URL(string: target.urlScheme)
        return SetupDiagnosis(
            everFired: AutomationVerification.hasFired(targetId: target.id),
            canReopen: scheme.map { UIApplication.shared.canOpenURL($0) } ?? false,
            iosVersion: UIDevice.current.systemVersion
        )
    }

    /// The most likely cause, phrased for the user.
    func likelyCause(appName: String) -> String {
        if !everFired {
            return "The automation hasn't run yet. It may be missing, disabled, set to the wrong app, or “Ask Before Running” is still on."
        }
        if !canReopen {
            return "The reflection is firing, but we can't reopen \(appName) — its link (URL scheme) looks wrong, so “Open” can't send you back."
        }
        return "Setup looks correct. Let's test it live."
    }

    /// Copyable, PII-free report for a bug ticket — booleans + version + count only,
    /// never the names of the apps the user tracks.
    func report(targetCount: Int) -> String {
        "Attention Mirror diagnostics — iOS \(iosVersion); everFired=\(everFired); canReopen=\(canReopen); apps=\(targetCount)"
    }
}

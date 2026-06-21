import Foundation

/// Tracks whether the Shortcuts automation has fired at least once per target,
/// so `SetupAutomationView` can show a "✓ working" confirmation (0001's
/// onboarding-verification requirement). Backed by UserDefaults — simple and
/// sufficient for the prototype.
enum AutomationVerification {
    private static let key = "automation.fired.targetIds"

    static func recordFired(targetId: UUID) {
        var ids = Set(firedTargetIds())
        ids.insert(targetId)
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
    }

    static func hasFired(targetId: UUID) -> Bool {
        firedTargetIds().contains(targetId)
    }

    // Quick-mode (0013): one multi-app automation → verify "any reflection fired".
    private static let anyKey = "automation.fired.any"
    static func recordAnyFired() { UserDefaults.standard.set(true, forKey: anyKey) }
    static func hasAnyFired() -> Bool {
        UserDefaults.standard.bool(forKey: anyKey) || !firedTargetIds().isEmpty
    }

    private static func firedTargetIds() -> [UUID] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init)
    }
}

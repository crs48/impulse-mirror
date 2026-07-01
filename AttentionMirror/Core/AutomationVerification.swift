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

    private static func firedTargetIds() -> [UUID] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init)
    }
}

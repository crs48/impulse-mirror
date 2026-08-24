import Foundation

/// Tracks whether the Shortcuts automation has fired at least once per target,
/// so `SetupAutomationView` can show a "✓ working" confirmation (0001's
/// onboarding-verification requirement). Backed by UserDefaults — simple and
/// sufficient for the prototype.
enum AutomationVerification {
    private static let key = "automation.fired.targetIds"
    private static let lastKey = "automation.lastFiring"

    static func recordFired(targetId: UUID) {
        var ids = Set(firedTargetIds())
        ids.insert(targetId)
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
        UserDefaults.standard.set(["id": targetId.uuidString,
                                   "at": Date().timeIntervalSince1970],
                                  forKey: lastKey)
    }

    /// The most recent firing, whatever its target (0078): the connect
    /// guide's test uses it to tell "fired for the WRONG app" (the action's
    /// App field points elsewhere) from "did not fire at all". Device-local
    /// on purpose, like the cooldown stamps — a firing on the phone says
    /// nothing about the Mac.
    static var lastFiring: (targetId: UUID, at: Date)? {
        guard let dict = UserDefaults.standard.dictionary(forKey: lastKey),
              let idString = dict["id"] as? String,
              let id = UUID(uuidString: idString),
              let at = dict["at"] as? TimeInterval else { return nil }
        return (id, Date(timeIntervalSince1970: at))
    }

    static func hasFired(targetId: UUID) -> Bool {
        firedTargetIds().contains(targetId)
    }

    /// Housekeeping for an untracked target (0054): untracking removes the app's
    /// generated action, so a re-track legitimately starts back at "Test" — and
    /// the id doesn't sit in UserDefaults forever.
    static func forget(targetId: UUID) {
        var ids = Set(firedTargetIds())
        ids.remove(targetId)
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
    }

    private static func firedTargetIds() -> [UUID] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init)
    }
}

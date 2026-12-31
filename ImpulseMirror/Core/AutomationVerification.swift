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

    /// Whether this target still needs the Shortcuts walk. One platform-aware
    /// answer, owned here, so the three surfaces that ask (the home row, the
    /// mirror's setup state, the catalog's manage-vs-setup fork) cannot each
    /// invent their own. iOS only in substance: the Mac intercepts through
    /// its activation observer and builds no automation, so nothing there
    /// ever records a firing — keying Mac UI on `hasFired` showed "Set up"
    /// over months of real counts (review, 2026-08-24).
    static func setupPending(targetId: UUID) -> Bool {
        #if os(iOS)
        return !hasFired(targetId: targetId)
        #else
        return false
        #endif
    }

    /// The same question about a whole mirror (0094), and the one a screen
    /// should ask. A mirror the person named themself is finished the moment
    /// it has a name: it may be a book. So nothing about it is ever pending,
    /// and no glyph, guide or banner may say so.
    static func setupPending(for target: Target) -> Bool {
        !target.isCustom && setupPending(targetId: target.id)
    }

    /// Is tapping it the only way this mirror ever asks (0094)? True for one
    /// the person named themself, until an automation has fired for it. Those
    /// have no style to show, nothing to pause and nothing to reconnect; what
    /// they can be offered, once and quietly, is an app to connect to.
    static func isByHandOnly(_ target: Target) -> Bool {
        target.isCustom && !hasFired(targetId: target.id)
    }

    /// Housekeeping for an untracked target (0054): untracking removes the app's
    /// generated action, so a re-track legitimately starts back at "Test" — and
    /// the id doesn't sit in UserDefaults forever. That promise covers
    /// `lastFiring` too (review, 2026-08-24): a forgotten target's UUID must
    /// not linger there either.
    static func forget(targetId: UUID) {
        var ids = Set(firedTargetIds())
        ids.remove(targetId)
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
        if let last = lastFiring, last.targetId == targetId {
            UserDefaults.standard.removeObject(forKey: lastKey)
        }
    }

    private static func firedTargetIds() -> [UUID] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init)
    }
}

import Foundation

/// Prevents deep-link re-trigger loops (0013): opening the target app from the
/// reflection can re-fire the "app opened" automation. After we send the user
/// onward we stamp a short cooldown; a re-fire within the window is skipped.
enum ReflectCooldown {
    private static var lastByApp: [UUID: Date] = [:]
    static let window: TimeInterval = 20

    @MainActor
    static func shouldReflect(_ id: UUID, now: Date = Date()) -> Bool {
        if let last = lastByApp[id], now.timeIntervalSince(last) < window { return false }
        return true
    }

    @MainActor
    static func stamp(_ id: UUID, at: Date = Date()) { lastByApp[id] = at }
}

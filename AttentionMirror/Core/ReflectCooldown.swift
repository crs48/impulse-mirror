import Foundation

/// Prevents deep-link re-trigger loops (0013): opening the target app from the
/// reflection can re-fire the "app opened" automation. After we send the user
/// onward we stamp a short cooldown; a re-fire within the window is skipped.
enum ReflectCooldown {
    private static var lastByApp: [UUID: Date] = [:]
    private static var lastAny: Date?
    static let window: TimeInterval = 20

    @MainActor
    static func shouldReflect(_ id: UUID, now: Date = Date()) -> Bool {
        if let last = lastByApp[id], now.timeIntervalSince(last) < window { return false }
        return true
    }

    /// For multi-app quick mode (0013), where we don't know which app fired:
    /// suppress a reflection if *any* just happened (still a re-trigger loop).
    @MainActor
    static func shouldReflectAny(now: Date = Date()) -> Bool {
        if let last = lastAny, now.timeIntervalSince(last) < window { return false }
        return true
    }

    @MainActor
    static func stamp(_ id: UUID, at: Date = Date()) {
        lastByApp[id] = at
        lastAny = at
    }

    /// Quick mode (0013): we don't know which app fired (e.g. the user cancelled
    /// the "which app?" chooser), so stamp only the any-app window — enough to keep
    /// a re-fire from re-intercepting before they can reach the app.
    @MainActor
    static func stampAny(at: Date = Date()) {
        lastAny = at
    }
}

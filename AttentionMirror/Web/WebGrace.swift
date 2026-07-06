import Foundation

/// The web grace period (0033) — `ReflectCooldown`'s pattern generalized to web
/// rules and moved into the App Group suite so the app, the Safari extension
/// handler, and (via the synced copy in `browser.storage.local`) the content
/// script all agree.
///
/// Two windows, both plain expiry timestamps keyed by rule id:
/// - **Pass** (default 10 min): granted by tapping Proceed on the interstitial
///   or by resolving the in-app web reflection. Revisits, reloads, and SPA
///   navigations on the rule don't re-prompt while it's active.
/// - **Bounce** (60s): stamped on any interstitial/reflection resolution so an
///   accidental back-swipe or OAuth round trip never re-prompts, even without
///   a full pass.
///
/// Compiled into the app AND the Safari extension handler — keep it lean.
enum WebGrace {
    static let defaultPassMinutes = 10
    static let bounceWindow: TimeInterval = 60

    private static let passesKey = "web.passes"     // [ruleId: epoch seconds until]
    private static let bouncesKey = "web.bounces"   // [ruleId: epoch seconds until]

    /// No active pass or bounce → the interstitial / reflection should show.
    static func shouldReflect(_ id: UUID, now: Date = Date(),
                              suite: UserDefaults = AppGroup.defaults) -> Bool {
        !active(id, key: passesKey, now: now, suite: suite)
            && !active(id, key: bouncesKey, now: now, suite: suite)
    }

    static func grantPass(_ id: UUID, minutes: Int = defaultPassMinutes,
                          now: Date = Date(), suite: UserDefaults = AppGroup.defaults) {
        stamp(id, key: passesKey, until: now.addingTimeInterval(TimeInterval(minutes) * 60), suite: suite)
    }

    static func stampBounce(_ id: UUID, now: Date = Date(),
                            suite: UserDefaults = AppGroup.defaults) {
        stamp(id, key: bouncesKey, until: now.addingTimeInterval(bounceWindow), suite: suite)
    }

    static func passUntil(_ id: UUID, suite: UserDefaults = AppGroup.defaults) -> Date? {
        guard let epoch = (suite.dictionary(forKey: passesKey) as? [String: Double])?[id.uuidString]
        else { return nil }
        return Date(timeIntervalSince1970: epoch)
    }

    /// Every not-yet-expired pass, as `[ruleId: epoch until]` — the shape the
    /// extension handler replies to `pullRules`/`checkPass` with, so the JS side
    /// can mirror it straight into `browser.storage.local`.
    static func activePasses(now: Date = Date(),
                             suite: UserDefaults = AppGroup.defaults) -> [String: Double] {
        let all = (suite.dictionary(forKey: passesKey) as? [String: Double]) ?? [:]
        return all.filter { $0.value > now.timeIntervalSince1970 }
    }

    private static func active(_ id: UUID, key: String, now: Date, suite: UserDefaults) -> Bool {
        guard let until = (suite.dictionary(forKey: key) as? [String: Double])?[id.uuidString]
        else { return false }
        return until > now.timeIntervalSince1970
    }

    private static func stamp(_ id: UUID, key: String, until: Date, suite: UserDefaults) {
        var dict = (suite.dictionary(forKey: key) as? [String: Double]) ?? [:]
        let nowEpoch = Date().timeIntervalSince1970
        dict = dict.filter { $0.value > nowEpoch }          // drop expired entries as we go
        dict[id.uuidString] = until.timeIntervalSince1970
        suite.set(dict, forKey: key)
    }
}

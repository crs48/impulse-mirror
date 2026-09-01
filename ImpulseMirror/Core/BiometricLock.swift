import LocalAuthentication

/// The flat app lock's authentication gate (0054): Face ID / Touch ID /
/// passcode. On devices without any of them enrolled it allows access —
/// fail-open to avoid lockouts — which is why `SettingsView` refuses to arm
/// the lock there in the first place.
enum BiometricLock {
    /// What the auth method is called in user-facing copy. iOS devices that
    /// arm the lock have Face ID (or Touch ID, close enough for copy); a Mac
    /// authenticates with Touch ID or the login password.
    static var uiName: String {
        #if os(macOS)
        "Touch ID or your password"
        #else
        "Face ID"
        #endif
    }

    /// Whether the device can authenticate at all (biometrics or passcode).
    /// When false, `SettingsView` refuses to arm the app lock: `authenticate`
    /// fails OPEN to avoid lockouts, which would make an armed lock decorative
    /// (0054 review, pass 2 — a passwordless Mac is the concrete case).
    static var isAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return true   // no biometrics/passcode available → don't lock out
        }
        return await withCheckedContinuation { cont in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
                cont.resume(returning: ok)
            }
        }
    }
}

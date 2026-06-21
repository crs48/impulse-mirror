import LocalAuthentication

/// Face ID / passcode gate for sensitive content (0002). On devices/simulators
/// without biometrics enrolled, it allows access (so the prototype is testable);
/// on real hardware with a sensitive target, it requires authentication.
enum BiometricLock {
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

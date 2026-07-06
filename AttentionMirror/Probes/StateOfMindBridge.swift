import Foundation
#if canImport(HealthKit)
import HealthKit
#endif

/// Optional bridge (0025) — when the user opts in (`ProbeSettings.writeToHealth`),
/// the mood meter *also* writes an `HKStateOfMind` momentary-emotion sample to Apple
/// Health, so the signal flows there too. **iOS 18+, opt-in, best-effort**: it
/// requests authorization on first use and silently no-ops if HealthKit / the
/// entitlement isn't available. Nothing else in the app depends on it.
enum StateOfMindBridge {

    /// Write a momentary emotion. `valence` is 0…1 from the mood meter; mapped to
    /// HealthKit's −1…1. No-ops below iOS 18 or without HealthKit.
    static func logMood(valence01: Double) async {
        #if canImport(HealthKit)
        // HealthKit's *headers* exist on macOS too (0034) — the availability gate
        // needs the macOS floor, and `isHealthDataAvailable()` is what actually
        // returns false there, turning the whole call into the intended no-op.
        guard #available(iOS 18.0, macOS 15.0, *), HKHealthStore.isHealthDataAvailable() else { return }
        let store = HKHealthStore()
        let type = HKObjectType.stateOfMindType()
        do {
            try await store.requestAuthorization(toShare: [type], read: [])
            let valence = max(-1, min(1, valence01 * 2 - 1))   // 0…1 → −1…1
            let sample = HKStateOfMind(date: Date(),
                                       kind: .momentaryEmotion,
                                       valence: valence,
                                       labels: [],
                                       associations: [])
            try await store.save(sample)
        } catch {
            // Best-effort: no entitlement / denied / unavailable → quietly skip.
        }
        #endif
    }
}

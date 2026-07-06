import Foundation
import Observation

/// User-tunable probe settings (0025) — which momentary-state packs are in play and
/// how much "spice" (how many probes a session may weave in). Mirrors
/// `CheckInSettings` / `Personalization`. Default: all packs on, light cadence.
@MainActor
@Observable
final class ProbeSettings {
    static let shared = ProbeSettings()

    private let packsKey = "probes.optedPacks"
    private let spiceKey = "probes.spice"
    private let healthKey = "probes.writeToHealth"

    /// Opt-in packs (mood / energy / hydration / hunger / social). Off → its probes
    /// never weave in.
    var optedPackIds: Set<String> {
        didSet { UserDefaults.standard.set(Array(optedPackIds), forKey: packsKey) }
    }
    /// 0 = never, 1 = a little (≈1 probe/session), 2 = more (cap), 3 = most.
    var spice: Int { didSet { UserDefaults.standard.set(spice, forKey: spiceKey) } }
    /// Opt-in: also write the mood meter to Apple Health (`HKStateOfMind`, iOS 18+).
    /// Default OFF — nothing leaves the device unless the user turns this on.
    var writeToHealth: Bool { didSet { UserDefaults.standard.set(writeToHealth, forKey: healthKey) } }

    private init() {
        let d = UserDefaults.standard
        if let saved = d.stringArray(forKey: packsKey) {
            optedPackIds = Set(saved)
        } else {
            optedPackIds = Set(ProbeCatalog.packIds)   // default: all packs on
        }
        spice = (d.object(forKey: spiceKey) as? Int) ?? 1
        writeToHealth = d.bool(forKey: healthKey)
    }
}

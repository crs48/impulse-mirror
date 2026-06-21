import Foundation
import Observation

/// Granular, revisable research consent (0008). Separate toggles for surveys
/// (knowingly answered) and telemetry (deferred). Default OFF; withdrawable.
@MainActor
@Observable
final class ConsentStore {
    static let shared = ConsentStore()

    private let surveysKey = "research.surveysOptIn"

    var surveysOptIn: Bool {
        didSet { UserDefaults.standard.set(surveysOptIn, forKey: surveysKey) }
    }

    private init() {
        surveysOptIn = UserDefaults.standard.bool(forKey: surveysKey)
    }
}

/// The hard gate (0008): research code can only ever see knowingly-given surveys
/// or DP-aggregated non-sensitive data — never the product's behavioral logs
/// (which include sensitive/NSFW targets, 0002).
enum DataSource { case knowingSurvey, aggregateNonSensitive, productBehavioralLogs }

enum ResearchEligibility {
    static func eligible(_ source: DataSource) -> Bool {
        switch source {
        case .knowingSurvey, .aggregateNonSensitive: return true
        case .productBehavioralLogs: return false   // includes NSFW (0002) — NEVER
        }
    }
}

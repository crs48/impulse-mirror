import Foundation

/// Stop asking a provider that is plainly down (0056).
///
/// The backoff in `ReviewOutbox` bounds retries *per week*; this bounds them
/// across weeks. They are different failures: a backfill run examines up to four
/// owed weeks in one pass, and with a dead key or an outage every one of them
/// makes its own doomed request. Four calls to learn one fact is three too many
/// when the budget is $0.05 a week.
///
/// Deliberately process-scoped and not persisted. A breaker that survives a
/// relaunch would need its own storage, its own reset rule, and its own
/// staleness bug; the outbox's backoff already covers the across-launch case,
/// and this only has to cover the burst inside one wake.
@MainActor
enum ProviderBreaker {
    /// Consecutive transport failures before the breaker opens.
    static let threshold = 3

    private static var consecutiveFailures = 0

    /// True when the breaker is open and further attempts should be skipped.
    static var isOpen: Bool { consecutiveFailures >= threshold }

    /// A transport-class failure — the breaker counts these.
    ///
    /// Errors *about the request* do not count: a below-floor digest or a
    /// malformed response says nothing about whether the provider is reachable,
    /// and counting them would open the breaker on a bug of ours.
    static func recordFailure(_ error: ReviewError) {
        switch error {
        case .upstream, .truncated:
            consecutiveFailures += 1
            if consecutiveFailures == threshold {
                Log.review.notice("provider breaker open after \(threshold, privacy: .public) failures")
            }
        case .belowEvidenceFloor, .missingKey, .malformedResponse, .serviceNotConfigured:
            break
        }
    }

    /// Any success anywhere closes it — a review written, or a key obtained.
    static func recordSuccess() {
        if consecutiveFailures > 0 {
            Log.review.notice("provider breaker closed")
        }
        consecutiveFailures = 0
    }

    /// For tests, and for the DEBUG affordances that want a clean slate.
    static func reset() { consecutiveFailures = 0 }
}

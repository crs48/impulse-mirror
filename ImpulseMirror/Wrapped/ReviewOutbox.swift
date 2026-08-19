import Foundation

/// What the pipeline knows about one owed week (0056).
///
/// This replaces `wrapped.consideredWeeks`, a plain `[String]` of weeks that had
/// been settled. That array was enough to be *correct* — it stopped a settled
/// week being re-examined — and nowhere near enough to be *robust*: there was no
/// record of how many times a week had been attempted, what failed, or when it
/// was reasonable to try again. Every wake source therefore retried immediately,
/// so ten app launches during a provider outage made ten failing model calls
/// against a key with a $0.05 weekly budget.
///
/// The shape is deliberately the one every server-side digest pipeline converges
/// on — an attempt count, a last error, a next-attempt time, a terminal state —
/// because the problem is the same one. daily.dev calls the terminal bucket a
/// dead letter queue; here it is `state == .failed`, rendered in Diagnostics.
struct ReviewWeekRecord: Codable, Equatable, Identifiable {
    enum State: String, Codable {
        /// Attempted, not settled: the next wake will try again once
        /// `nextAttemptAfter` passes.
        case open
        /// A review exists on disk. Terminal.
        case produced
        /// Below the evidence floor, or no reaches at all. Terminal, correct,
        /// and **not** a failure — it must never reach the error stream.
        case silent
        /// Every attempt failed and the deadline passed. Terminal until the
        /// user asks for a retry.
        case failed
    }

    var weekEnding: String
    var state: State
    var attempts: Int = 0
    var firstAttemptAt: Date?
    var lastAttemptAt: Date?
    /// `ReviewError.telemetryCode` — a closed vocabulary, never content.
    var lastErrorCode: String?
    /// Earliest moment a further attempt is worth making. Nil means "now".
    var nextAttemptAfter: Date?

    var id: String { weekEnding }

    var isSettled: Bool { state != .open }
}

/// The owed-week ledger: which weeks are settled, which are waiting, and how
/// long to wait (0056).
///
/// Persisted in UserDefaults like the array it replaces — this is scheduling
/// metadata, not user content, and it must be readable on a locked device
/// during a background wake.
@MainActor
final class ReviewOutbox {
    static let shared = ReviewOutbox()

    /// The pre-0056 key, read once by `carryAcross` and then removed.
    static let legacyConsideredKey = "wrapped.consideredWeeks"
    static let storageKey = "wrapped.outbox"

    /// Backoff ceiling. Six hours against the fifteen-hour deadline leaves at
    /// least two clean attempts after the first failure — enough that a blip
    /// does not cost the week, short enough that a recovery is not waited out.
    static let maxBackoff: TimeInterval = 6 * 3600

    private let defaults: UserDefaults
    private(set) var records: [String: ReviewWeekRecord]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.records = Self.load(defaults)
    }

    // MARK: - Reading

    func record(for weekEnding: String) -> ReviewWeekRecord? { records[weekEnding] }

    /// Has this week been settled — written, correctly found to have nothing to
    /// say, or abandoned?
    func isSettled(_ weekEnding: String) -> Bool {
        records[weekEnding]?.isSettled ?? false
    }

    /// May we attempt this week right now? False while a backoff is in force.
    ///
    /// This is the check that turns ten launches during an outage into one
    /// request. Every wake source consults it, so there is no path that
    /// bypasses the backoff by arriving from a different direction.
    func mayAttempt(_ weekEnding: String, now: Date = Date()) -> Bool {
        guard let record = records[weekEnding] else { return true }
        if record.isSettled { return false }
        guard let next = record.nextAttemptAfter else { return true }
        return now >= next
    }

    /// Weeks that ended in failure, newest first — the dead letter queue.
    var failed: [ReviewWeekRecord] {
        records.values.filter { $0.state == .failed }.sorted { $0.weekEnding > $1.weekEnding }
    }

    // MARK: - Writing

    /// Record an attempt that did not settle the week, and schedule the next one.
    ///
    /// Backoff is `min(2^attempts hours, 6h)` — 1h, 2h, 4h, then 6h — measured
    /// from this attempt rather than from the close, so a device that wakes
    /// rarely is not penalised for the gaps.
    func recordRetry(_ weekEnding: String, code: String?, now: Date = Date()) {
        var record = records[weekEnding] ?? ReviewWeekRecord(weekEnding: weekEnding, state: .open)
        record.state = .open
        record.attempts += 1
        record.firstAttemptAt = record.firstAttemptAt ?? now
        record.lastAttemptAt = now
        record.lastErrorCode = code
        let backoff = min(pow(2.0, Double(record.attempts)) * 3600, Self.maxBackoff)
        record.nextAttemptAfter = now.addingTimeInterval(backoff)
        save(record)
    }

    /// Settle a week. `produced` and `silent` are successes in the sense that
    /// matters here — the week is answered and will not be examined again.
    func settle(_ weekEnding: String,
                as state: ReviewWeekRecord.State,
                code: String? = nil,
                now: Date = Date()) {
        var record = records[weekEnding] ?? ReviewWeekRecord(weekEnding: weekEnding, state: .open)
        record.state = state
        record.lastAttemptAt = now
        record.nextAttemptAfter = nil
        if code != nil { record.lastErrorCode = code }
        save(record)
    }

    /// Forget a week entirely, so it can be generated again — used when its
    /// stored review is purged as a pre-0054 artifact, and by "Try again" on a
    /// failed week.
    func forget(_ weekEnding: String) {
        records.removeValue(forKey: weekEnding)
        persist()
    }

    /// Re-open a failed week for one more go, clearing the backoff. The manual
    /// retry: the user has decided the outage is over, and asking them to wait
    /// out a backoff they cannot see would be absurd.
    func retryNow(_ weekEnding: String) {
        guard var record = records[weekEnding] else { return }
        record.state = .open
        record.attempts = 0
        record.nextAttemptAfter = nil
        save(record)
    }

    // MARK: - Migration

    /// Read the pre-0056 `[String]` across, then remove it (0056).
    ///
    /// Without this every install re-examines and re-latches its recent weeks
    /// once — harmless, since a week with a stored review is refused by
    /// `weekExists` anyway, but it would also re-mint a research contribution
    /// and briefly show settled weeks as unwritten. Cheap to do properly.
    func carryAcross() {
        guard let legacy = defaults.stringArray(forKey: Self.legacyConsideredKey) else { return }
        for week in legacy where records[week] == nil {
            // `silent` rather than `produced`: the old array did not distinguish
            // them, and the store is the authority on whether a review exists.
            // What matters is only that the week is settled.
            records[week] = ReviewWeekRecord(weekEnding: week, state: .silent)
        }
        persist()
        defaults.removeObject(forKey: Self.legacyConsideredKey)
        Log.review.notice("outbox carried \(legacy.count, privacy: .public) pre-0056 weeks across")
    }

    // MARK: - Storage

    private func save(_ record: ReviewWeekRecord) {
        records[record.weekEnding] = record
        persist()
    }

    private func persist() {
        // Bounded like the array it replaces: the list only has to outlive the
        // weeks `owedCloses` still examines. Failed weeks are kept preferentially
        // — they are the ones somebody may still want to look at.
        let keep = records.values
            .sorted { ($0.state == .failed ? "1" : "0") + $0.weekEnding
                    > ($1.state == .failed ? "1" : "0") + $1.weekEnding }
            .prefix(WeeklyReviewCoordinator.backfillCloses + 4)
        records = Dictionary(uniqueKeysWithValues: keep.map { ($0.weekEnding, $0) })
        guard let data = try? JSONEncoder().encode(Array(records.values)) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    private static func load(_ defaults: UserDefaults) -> [String: ReviewWeekRecord] {
        guard let data = defaults.data(forKey: storageKey),
              let rows = try? JSONDecoder().decode([ReviewWeekRecord].self, from: data)
        else { return [:] }
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.weekEnding, $0) })
    }
}

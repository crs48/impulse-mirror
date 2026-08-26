import Foundation
import Observation

/// One wake attempt and what came of it (0056).
///
/// The receipt. Before this there was no record anywhere — on the device, in
/// analytics, or at the desk — that a weekly generation had even been attempted,
/// so "did anything happen last Sunday?" was not a question the app could
/// answer about itself. Every field is an enum, a date, or a closed-vocabulary
/// code: there is no place to put content, by construction, exactly like
/// `FailureRecord`.
struct ReviewRun: Codable, Equatable, Identifiable {
    /// Which trigger did the work. The wake-source redundancy property is only
    /// checkable if the answer is recorded — this column is what turns "does the
    /// pre-warm ever actually win?" from a guess into a count.
    enum Source: String, Codable {
        case background
        case foreground
        case debug
    }

    enum Outcome: String, Codable {
        case produced
        case silent
        case retry
        case failed
    }

    var at: Date
    var weekEnding: String
    var source: Source
    var outcome: Outcome
    /// The model that actually wrote it. Never "template" after 0056 — if this
    /// ever reads "template" again, something reintroduced the floor.
    var writer: String?
    /// `ReviewError.telemetryCode`.
    var errorCode: String?

    var id: String { "\(at.timeIntervalSince1970)-\(weekEnding)-\(outcome.rawValue)" }
}

/// A short, bounded history of generation attempts, on device.
///
/// Deliberately a projection rather than a second source of truth: `ReviewOutbox`
/// owns what is *owed*, this owns what *happened*. Losing it loses history, not
/// correctness.
///
/// **Read-only since the 0080 swap**: the weekly generation that wrote these
/// rows is retired, so the log only replays history in Diagnostics'
/// "Report attempts" section (renamed from "Weekly review attempts" by WP10;
/// nothing writes new rows — a candidate for a future tidy once card-era
/// devices have no history worth reading). (`ReviewRun.Source` stays live
/// independently — the wake still names its trigger.)
@MainActor
@Observable
final class ReviewRunLog {
    static let shared = ReviewRunLog()

    static let storageKey = "wrapped.runLog"
    /// Enough to cover a month of Sundays plus the retries around them, and
    /// short enough that nobody has to think about the size of a UserDefaults
    /// value.
    static let limit = 40

    private let defaults: UserDefaults
    private(set) var runs: [ReviewRun] = []      // newest first

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let rows = try? JSONDecoder().decode([ReviewRun].self, from: data) {
            runs = rows
        }
    }

    func record(week: String,
                source: ReviewRun.Source,
                outcome: ReviewRun.Outcome,
                writer: String?,
                errorCode: String?,
                at: Date = Date()) {
        runs.insert(ReviewRun(at: at, weekEnding: week, source: source,
                              outcome: outcome, writer: writer, errorCode: errorCode),
                    at: 0)
        runs = Array(runs.prefix(Self.limit))
        persist()
    }

    /// The most recent run for a week, if any — what the status copy reads to
    /// explain itself.
    func lastRun(for weekEnding: String) -> ReviewRun? {
        runs.first { $0.weekEnding == weekEnding }
    }

    func clear() {
        runs = []
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(runs) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}

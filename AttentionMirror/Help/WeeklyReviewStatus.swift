import Foundation

/// "Where's my weekly review?" answered in a sentence (0051).
///
/// This is the user-facing half of the ledger. The generation path has three
/// terminal-ish states that used to be indistinguishable from the outside —
/// produced, correctly-nothing, and broken — and a user could only ever observe
/// the absence. Reading the same latch and store the coordinator writes turns
/// that absence into an explanation.
///
/// Deliberately reads state rather than recording new state: nothing here is a
/// second source of truth that could drift from `WeeklyReviewCoordinator`.
enum WeeklyReviewStatus {
    @MainActor
    static func describe(now: Date = Date(),
                         store: ReviewStore = .shared,
                         ledger: FailureLog = .shared,
                         defaults: UserDefaults = .standard) -> String {
        guard let close = WeeklyReviewCoordinator.lastClose(now: now) else {
            return "No week has closed yet."
        }
        let weekEnding = dayString(close)

        if let review = store.review(for: weekEnding) {
            let when = review.generatedAt.formatted(date: .abbreviated, time: .shortened)
            return "Ready — written \(when)."
        }

        let latched = defaults.string(forKey: "wrapped.lastConsideredWeek") == weekEnding
        // A latched week with no stored review is the deliberate silence: the week
        // was below the evidence floor, which is a correct answer, not a fault.
        if latched {
            if ledger.records.contains(where: { $0.code == .reviewDigestEmpty
                                                && $0.detail == weekEnding }) {
                return "Nothing to review for the week ending \(weekEnding) — "
                    + "no reaches were logged. That is not a fault; there was "
                    + "simply nothing to say."
            }
            return "The week ending \(weekEnding) didn't have enough logged to be "
                + "worth a review. Next week will."
        }

        // Not latched and not stored: still open. Either the week is mid-generation
        // or an attempt failed and a later one will retry.
        if let failure = ledger.records.first(where: {
            [.reviewWriterThrew, .reviewSaveThrew, .reviewFetchThrew].contains($0.code)
        }) {
            return "Still working on the week ending \(weekEnding). The last "
                + "attempt failed (\(failure.code.rawValue)); it will try again "
                + "the next time you open the app."
        }
        return "The week ending \(weekEnding) hasn't been written yet — it will be "
            + "the next time you open the app."
    }

    private static func dayString(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}

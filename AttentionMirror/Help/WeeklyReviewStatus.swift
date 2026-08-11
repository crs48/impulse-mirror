import Foundation

/// "Where's my weekly review?" answered in a sentence (0051, made truthful by
/// 0056).
///
/// This is the user-facing half of the ledger. The generation path has several
/// terminal-ish states that used to be indistinguishable from the outside —
/// produced, correctly-nothing, and broken — and a user could only ever observe
/// the absence. Reading the same outbox the coordinator writes turns that
/// absence into an explanation.
///
/// The "last attempt failed" branch was **unreachable before 0056**: it looked
/// for `reviewWriterThrew` in the ledger, and nothing in shipping code ever
/// recorded it. A user whose model call failed every Sunday was told, forever,
/// that their review "hasn't been written yet". Both halves are fixed — the code
/// is recorded now, and a week past the deadline says so outright instead of
/// implying one more foreground will fix it.
///
/// Deliberately reads state rather than recording new state: nothing here is a
/// second source of truth that could drift from `WeeklyReviewCoordinator`.
enum WeeklyReviewStatus {
    @MainActor
    static func describe(now: Date = Date(),
                         store: ReviewStore = .shared,
                         ledger: FailureLog = .shared,
                         outbox: ReviewOutbox = .shared,
                         // Not defaulted to `EntitlementState.shared.isSubscribed`
                         // directly: a default argument is evaluated in a
                         // nonisolated context, and that property is
                         // main-actor-isolated. Nil therefore means "ask the
                         // shared state", which is also what the shared state
                         // says before StoreKit has answered — the two nils
                         // want the same behaviour, so collapsing them costs
                         // nothing.
                         isSubscribed: Bool? = nil,
                         // Same convention as `isSubscribed` (0069): nil means
                         // "ask the shared state". Tests pin it; the app lets
                         // it fall through to whatever StoreKit last said.
                         phase: SubscriptionSnapshot.Phase? = nil) -> String {
        let subscribed = isSubscribed ?? EntitlementState.shared.isSubscribed
        let phase = phase ?? EntitlementState.shared.snapshot?.phase

        // 0069 — the two billing states, ahead of everything: a declined card
        // is the one problem the subscriber can fix in thirty seconds, and
        // before this the app either said nothing (grace) or invited a paying
        // subscriber to subscribe (billing retry — the entitlement is gone, so
        // the `subscribed == false` branch below would catch it and say
        // exactly the wrong thing).
        if phase == .billingRetry {
            return "Your subscription's payment didn't go through, so weekly "
                + "reviews are paused. Updating your payment method in the App "
                + "Store brings them back — no need to subscribe again."
        }
        let gracePrefix = phase == .gracePeriod
            ? "Your payment didn't go through — reviews keep working while "
                + "Apple retries, but check your payment method in the App Store. "
            : ""
        // 0061 — the fifth case, and the only one that is not about a failure.
        // Before it, a non-subscriber read "hasn't been written yet — it will be
        // the next time you open the app", which is both untrue and unactionable:
        // no wake will ever write it, because no key will ever be minted. An
        // invitation is the honest answer, and it comes first because every
        // sentence below it presumes a pipeline that is allowed to run.
        //
        // `nil` — StoreKit has not answered yet — deliberately falls through
        // rather than guessing. A subscriber told they need to subscribe is a
        // worse error than a moment of the older copy.
        if subscribed == false {
            return "Weekly reviews are part of the subscription. "
                + "Everything else — tracking, reflecting, your mirrors and your "
                + "journal — stays free and stays on this device."
        }
        return gracePrefix + pipelineStatus(now: now, store: store,
                                            ledger: ledger, outbox: outbox)
    }

    /// The pipeline's own answer, split out (0069) so the grace-period warning
    /// can precede every branch of it without touching any.
    @MainActor
    private static func pipelineStatus(now: Date,
                                       store: ReviewStore,
                                       ledger: FailureLog,
                                       outbox: ReviewOutbox) -> String {
        guard let close = WeeklyReviewCoordinator.lastClose(now: now) else {
            return "No week has closed yet."
        }
        // The key identifies the close; the label is what a person reads. They
        // differ only under a cadence that closes more than once a day, where a
        // bare key ("2026-08-01-08") would leak an internal format into copy.
        let weekEnding = WeeklyReviewCoordinator.closeKey(close)
        let label = WeeklyReviewCoordinator.label(forKey: weekEnding)

        if let review = store.review(for: weekEnding) {
            let when = review.generatedAt.formatted(date: .abbreviated, time: .shortened)
            return "Ready — written \(when)."
        }

        switch outbox.record(for: weekEnding)?.state {
        case .failed:
            // 0056 — the honest version. No template stood in, so there is
            // genuinely nothing to show, and saying so beats a sentence that
            // promises the next foreground will fix it.
            return "The week ending \(label) couldn't be written"
                + reason(outbox.record(for: weekEnding)?.lastErrorCode)
                + ". We've been told about it — you can try again below."

        case .silent:
            // A settled-silent week is the deliberate silence: below the
            // evidence floor, which is a correct answer, not a fault.
            if ledger.records.contains(where: { $0.code == .reviewDigestEmpty
                                                && $0.detail == weekEnding }) {
                return "Nothing to review for the week ending \(label) — "
                    + "no reaches were logged. That is not a fault; there was "
                    + "simply nothing to say."
            }
            return "The week ending \(label) didn't have enough logged to be "
                + "worth a review. Next week will."

        case .produced:
            // Settled as produced with no stored review is a contradiction —
            // the store is the authority, so report the absence plainly.
            return "The week ending \(label) was written but can't be found."

        case .open, .none:
            // Still open: mid-generation, or an attempt failed and a later one
            // will retry. Say which, and when.
            if let record = outbox.record(for: weekEnding), record.attempts > 0 {
                let again = record.nextAttemptAfter.map {
                    " It will try again after \($0.formatted(date: .omitted, time: .shortened))."
                } ?? " It will try again the next time you open the app."
                return "Still working on the week ending \(label). "
                    + "The last attempt failed\(reason(record.lastErrorCode))."
                    + again
            }
            return "The week ending \(label) hasn't been written yet — it will be "
                + "the next time you open the app."
        }
    }

    /// Whether the closed week is one the user can ask to retry.
    @MainActor
    static func failedWeek(now: Date = Date(),
                           outbox: ReviewOutbox = .shared) -> String? {
        guard let close = WeeklyReviewCoordinator.lastClose(now: now) else { return nil }
        let weekEnding = WeeklyReviewCoordinator.closeKey(close)
        return outbox.record(for: weekEnding)?.state == .failed ? weekEnding : nil
    }

    /// Plain-English for a telemetry code. Deliberately a closed mapping: the
    /// codes are a closed vocabulary, and an interpolated `error` description
    /// would be one careless day away from putting provider text on screen.
    private static func reason(_ code: String?) -> String {
        switch code {
        case "missing_key":        " (we couldn't get a key for the writing service)"
        case "upstream_401", "upstream_403":
                                   " (the writing service refused our key)"
        case "upstream_429":       " (the writing service was rate limiting us)"
        case "truncated":          " (the writing service cut off mid-sentence)"
        case "malformed_response": " (the writing service sent something we couldn't read)"
        case "save_threw":         " (it was written but couldn't be saved)"
        case "fetch_threw":        " (your week's data couldn't be read)"
        case let other? where other.hasPrefix("upstream_"):
                                   " (the writing service was unavailable)"
        default:                   ""
        }
    }
}

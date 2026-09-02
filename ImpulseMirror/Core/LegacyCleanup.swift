import Foundation

/// One launch-time sweep of leftovers the store migration cannot reach (0054):
/// the deleted check-in feature's settings keys, the two singular defaults keys
/// 0055 replaced with lists, `SelfOpen`'s window (0059), stale tmp
/// export/diagnostics files, and journal audio stranded by a crash mid-recording.
/// Cheap, idempotent, safe to run on every launch.
@MainActor
enum LegacyCleanup {
    static func run() {
        carryForwardSingularKeys()

        for key in ["checkin.enabled", "checkin.cadence", "checkin.paused",
                    "checkin.packs", "checkin.requireAnswer",
                    // 0055 — both replaced by plural, bounded lists, and both
                    // read across by `carryForwardSingularKeys` first.
                    "wrapped.lastConsideredWeek",
                    "research.lastContributedWeek",
                    // 0059 — `SelfOpen`'s one-shot window, armed only by the deleted
                    // custom-app form's "Test return". `mark()` stamped the shared
                    // any-key and nothing else, so this is the whole namespace.
                    "selfOpen.lastAny",
                    // 0072 — the pre-rebuild onboarding's state. Deliberately NOT
                    // carried across into `firstRun.completed`: unlike 0055's keys
                    // these record no work worth preserving, and the flow they
                    // belonged to was switched off in c1d640a and has been
                    // unreachable ever since. `onboarding.step` in particular names
                    // a five-case vocabulary that no longer exists.
                    "onboarding.completed",
                    "onboarding.step",
                    "onboarding.setupTargetId"] {
            UserDefaults.standard.removeObject(forKey: key)
        }

        ReflectionsExport.cleanup()
        LedgerExport.cleanup()
        JournalRecorder.sweepOrphans()
    }

    /// 0055 turned two singular defaults keys into lists. Dropping the old value
    /// on the floor is not free, because both keys record *work already done*:
    ///
    /// - `wrapped.lastConsideredWeek` — forgetting it re-examines that week, and
    ///   since 0053 a re-examined week can mean a paid model request.
    /// - `research.lastContributedWeek` — forgetting it lets a week the corpus
    ///   already holds be contributed a second time, which double-counts one
    ///   device inside the k-anonymity gate.
    ///
    /// So the old value is read across into the new list before the key goes.
    /// Idempotent: once the singular key is gone this does nothing, and the
    /// append is a no-op if the week is already recorded.
    @MainActor
    private static func carryForwardSingularKeys() {
        let defaults = UserDefaults.standard

        // 0056 — the pre-0055 singular key first, into the pre-0056 array, which
        // `ReviewOutbox.carryAcross` then reads across in the same pass. Two
        // hops rather than one because the array's meaning ("settled") is what
        // the outbox needs, and a device upgrading from before 0055 has both.
        if let week = defaults.string(forKey: "wrapped.lastConsideredWeek") {
            var weeks = defaults.stringArray(forKey: ReviewOutbox.legacyConsideredKey) ?? []
            if !weeks.contains(week) {
                weeks.append(week)
                defaults.set(weeks, forKey: ReviewOutbox.legacyConsideredKey)
            }
        }
        // The array itself, into the outbox. Without this every install
        // re-examines its recent weeks once — which for a settled week means a
        // paid model request it should not make.
        ReviewOutbox.shared.carryAcross()

        if let week = defaults.string(forKey: "research.lastContributedWeek"),
           !ResearchContribution.contributed(week, defaults) {
            ResearchContribution.markContributed(week, defaults)
        }
    }
}

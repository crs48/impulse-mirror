import Foundation

/// One launch-time sweep of leftovers the store migration cannot reach (0054):
/// the deleted check-in feature's settings keys, the two singular defaults keys
/// 0055 replaced with lists, `SelfOpen`'s window (0059), stale tmp
/// export/diagnostics files, and journal audio stranded by a crash mid-recording.
/// Cheap, idempotent, safe to run on every launch.
///
/// Since the v2 reset (0080) it also owns the whole v1 *era*: the legacy
/// SwiftData store and the card-era weekly-review JSONs go, wholesale, on the
/// first launch that finds them — see `purgeLegacyLineage`.
@MainActor
enum LegacyCleanup {
    static func run() {
        purgeLegacyLineage()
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

    /// The v2 fresh-lineage purge (0080 finding 1): delete the v1 product's
    /// SwiftData store — `default.store`, its `-wal`/`-shm` sidecars, and any
    /// `*.broken` quarantine set — plus the card-era weekly-review JSONs.
    /// Chris's call: no real users, so the old data has no v2 home and is
    /// deleted, not migrated. `AppDatabase` opens the new lineage at a
    /// different file (`Study.store`) and never touches the old one, so
    /// nothing holds these files open when the sweep runs.
    ///
    /// **"First v2 launch" is detected by the legacy store file's existence,
    /// not a UserDefaults latch** (0065: no new per-device latches). Only v1
    /// builds create `default.store`; once deleted it never comes back, so
    /// every later launch is a free no-op — and, critically, review JSONs the
    /// still-alive old review flow writes *after* the upgrade survive, because
    /// they are only swept while the legacy store is present. A fresh install
    /// has neither file and skips everything.
    ///
    /// Parameterized for tests only; production callers use the defaults.
    static func purgeLegacyLineage(
        legacyStoreURL: URL = AppDatabase.legacyStoreURL,
        reviewsDirectory: URL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WeeklyReviews", isDirectory: true)
    ) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacyStoreURL.path) else { return }

        // The store and everything that shares its name prefix: -wal, -shm,
        // and the *.broken set a failed open may have quarantined (0054).
        let dir = legacyStoreURL.deletingLastPathComponent()
        let name = legacyStoreURL.lastPathComponent
        let siblings = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for item in siblings where item.lastPathComponent.hasPrefix(name) {
            try? fm.removeItem(at: item)
        }

        // The card-era review JSONs (`ReviewStore`'s files). Wholesale: the
        // era is dead (0080), and per-file structural detection — the 0054
        // purge rule in `ReviewStore.load` — is for eras that shared a store
        // with live data, which this one no longer does. JSONs only; anything
        // else in the directory is not ours to sweep.
        let reviews = (try? fm.contentsOfDirectory(at: reviewsDirectory,
                                                   includingPropertiesForKeys: nil)) ?? []
        for item in reviews where item.pathExtension == "json" {
            try? fm.removeItem(at: item)
        }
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

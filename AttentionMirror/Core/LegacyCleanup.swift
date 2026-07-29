import Foundation

/// One launch-time sweep of leftovers the store migration cannot reach (0054):
/// the deleted check-in feature's settings keys, stale tmp export/diagnostics
/// files, and journal audio stranded by a crash mid-recording. Cheap,
/// idempotent, safe to run on every launch.
@MainActor
enum LegacyCleanup {
    static func run() {
        for key in ["checkin.enabled", "checkin.cadence", "checkin.paused",
                    "checkin.packs", "checkin.requireAnswer",
                    // 0055 — both replaced by plural, bounded lists.
                    "wrapped.lastConsideredWeek",
                    "research.lastContributedWeek"] {
            UserDefaults.standard.removeObject(forKey: key)
        }

        ReflectionsExport.cleanup()
        LedgerExport.cleanup()
        JournalRecorder.sweepOrphans()
    }
}

import Foundation

/// "Where's my report?" answered in a sentence (0051's discipline, re-aimed
/// at studies by 0083 WP9) — the Diagnostics row that used to describe the
/// weekly review. Deliberately reads state rather than recording any:
/// nothing here is a second source of truth that could drift from
/// `StudyStore` or `StudyReportStore`.
///
/// No failure vocabulary on purpose: a study report is never abandoned
/// (`StudyReviewFlow`'s posture — every wake retries until it lands), so the
/// honest in-between answer is "being built", not an error code.
enum StudyReportStatus {
    @MainActor
    static func describe(store: StudyStore = .shared,
                         reports: StudyReportStore = .shared,
                         now: Date = Date()) -> String {
        // A live study answers for itself first: its report is the one the
        // user is waiting on.
        if let live = store.activeStudy {
            let app = live.target?.displayName ?? "your app"
            switch live.stateKind {
            case .purchased, .configured:
                return "Your \(app) study is paid for and waiting on setup. "
                    + "The report comes after its week and the closing questions."
            case .active:
                return "Your \(app) study is running. The report comes after "
                    + "day 7 and the closing questions."
            case .closingDue:
                return live.closingSurvey == nil
                    ? "Your week with \(app) is complete. The report is built "
                        + "right after the closing questions."
                    : "Your \(app) report is being built. It appears on the "
                        + "home screen when it is ready."
            default:
                break
            }
        }
        if let latest = reports.latest {
            let when = latest.generatedAt.formatted(date: .abbreviated,
                                                    time: .shortened)
            return "Your \(latest.report.meta.appName) report was built \(when). "
                + "It stays in your archive on the home screen."
        }
        return "No study report yet. Reports are built at the end of a week "
            + "study, after its closing questions."
    }
}

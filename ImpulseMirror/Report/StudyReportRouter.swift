import Foundation
import Observation

/// Routes a stored study report into a full-screen cover — the study-report
/// counterpart of the retired `WrappedReviewRouter` (0080 swap), and the
/// landing point for a tap on the "your report is ready" notification
/// (`ReviewNotificationDelegate.route`).
///
/// The transitional old home (`TargetsListView`) holds the cover today; WP9's
/// study-only home takes it over at integration. Presentation marks nothing
/// viewed — the cover does that once the report is actually on screen, so a
/// routed-but-never-rendered report keeps its unread state.
@MainActor
@Observable
final class StudyReportRouter {
    static let shared = StudyReportRouter()
    /// Not private: the tap routing is testable only if a test can hand it a
    /// router that is not the app-wide singleton.
    init() {}

    var presented: StoredStudyReport?

    func present(_ report: StoredStudyReport) {
        presented = report
    }

    func presentLatest(from reports: StudyReportStore = .shared) {
        if let latest = reports.latest { present(latest) }
    }

    func dismiss() { presented = nil }
}

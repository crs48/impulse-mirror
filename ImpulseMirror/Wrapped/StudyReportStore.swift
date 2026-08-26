import Foundation
import Observation

/// One generated study report, kept (0083 WP5): the rendered `StudyReport`
/// document plus the identity of the study that produced it. The document is
/// the artifact — the renderer already resolved every template and hid every
/// empty section, so the report view (WP7) renders this and adds nothing.
struct StoredStudyReport: Codable, Equatable, Identifiable {
    /// `Study.id` — the file's name and identity. UUIDs are forever (0065),
    /// so the report can never be orphaned from its study row.
    var studyId: UUID
    var generatedAt: Date
    var report: StudyReport
    var viewedAt: Date?

    var id: UUID { studyId }
}

/// JSON-file persistence for study reports — the new file family beside the
/// old weekly JSONs (0083 WP5), following `ReviewStore`'s conventions: one
/// file per artifact in Application Support, deliberately not SwiftData (a
/// report is an immutable document of its week, not a live row), throwing
/// `save` (0051: a report generated but not on disk must read as a retryable
/// failure, never a silent loss).
///
/// Its own directory (`StudyReports/`, a sibling of `WeeklyReviews/`) on
/// purpose: `ReviewStore.load` carries the card-era purge rule — pre-0054
/// weekly files are structurally detected and DELETED — and that rule must
/// keep meaning exactly what it means today. Study reports never pass through
/// it, and this store deletes nothing: a file that fails to read or decode is
/// SKIPPED (transient I/O, a downgrade) and never regenerated over by force —
/// `report(for:)` answering nil is what lets the wake write an honest
/// replacement.
@MainActor
@Observable
final class StudyReportStore {
    static let shared = StudyReportStore()

    private(set) var reports: [StoredStudyReport] = []   // newest first

    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudyReports", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory,
                                                 withIntermediateDirectories: true)
        load()
    }

    var latest: StoredStudyReport? { reports.first }

    func report(for studyId: UUID) -> StoredStudyReport? {
        reports.first { $0.studyId == studyId }
    }

    /// Persist a report. Throws (the 0051 lesson, inherited): the caller must
    /// treat a failed write as retryable and must NOT advance the study to
    /// `reportReady` over a report that never reached disk.
    func save(_ report: StoredStudyReport) throws {
        reports.removeAll { $0.studyId == report.studyId }
        reports.append(report)
        reports.sort { $0.generatedAt > $1.generatedAt }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(report).write(to: url(for: report.studyId),
                                         options: .atomic)
    }

    /// Marking a report read is not worth failing a UI interaction over — the
    /// `ReviewStore.markViewed` posture, verbatim.
    func markViewed(_ studyId: UUID) {
        guard var stored = report(for: studyId), stored.viewedAt == nil else { return }
        stored.viewedAt = Date()
        do {
            try save(stored)
        } catch {
            FailureLog.shared.record(.reviewSaveThrew, detail: "study markViewed")
        }
    }

    // MARK: - Files

    private func url(for studyId: UUID) -> URL {
        directory.appendingPathComponent(
            "study-\(studyId.uuidString.lowercased()).json")
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        reports = files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> StoredStudyReport? in
                // Read-or-skip, decode-or-skip; never delete. There is no old
                // era to purge in this family, and a downgrade must not eat
                // newer files (the ReviewStore rule, minus the purge).
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(StoredStudyReport.self, from: data)
            }
            .sorted { $0.generatedAt > $1.generatedAt }
    }
}

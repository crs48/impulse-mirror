import Foundation

/// The desk's validated proposals for one study, persisted at `closingDue`
/// BEFORE the closing UI runs (the Wave-3.5 sequencing fix): the pile
/// proposals the sort sorts and the quote picks D3 picks from. Cluster
/// assignments are NOT here — phase A merges those into `Reach.clusterId`,
/// where a re-assembled week already reads them.
///
/// A nil `piles` and nil `quotes` is a meaningful record, not an absence: the
/// desk was consulted (or the credit is permanently dead) and nothing more is
/// ever coming — which is exactly the latch that keeps a wake from presenting
/// a refused credit twice.
struct StoredStudyProposals: Codable, Equatable, Identifiable {
    /// `Study.id` — the file's name and identity, `StoredStudyReport`'s rule.
    var studyId: UUID
    var generatedAt: Date
    /// Validated pile proposals, in the frozen contract shape (≤24; verbatim
    /// names re-checked by `StudyMetrics` at consumption, same as the live
    /// wire path).
    var piles: [WeekInstance.Pile]?
    /// Validated quote picks (top ≤3, per-cluster ≤2, quotable subset only).
    var quotes: WeekInstance.Quotes?

    var id: UUID { studyId }
}

/// JSON-file persistence for study proposals — `StudyReportStore`'s
/// conventions, deliberately: one tiny file per study in its own Application
/// Support directory (`StudyProposals/`, a sibling of `StudyReports/`),
/// throwing `save` (0051: a desk answer that never reached disk must read as
/// a retryable failure, so the next wake honestly re-asks), and read-or-skip
/// on load — a file that fails to read or decode is SKIPPED, never deleted;
/// `proposals(for:)` answering nil is what lets the wake prepare a fresh one.
///
/// The file is NOT deleted when the report finalizes: it is tiny, and keeping
/// it makes a report regeneration debuggable against the exact proposals it
/// rendered from.
@MainActor
final class StudyProposalsStore {
    static let shared = StudyProposalsStore()

    private var stored: [StoredStudyProposals] = []

    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudyProposals", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory,
                                                 withIntermediateDirectories: true)
        load()
    }

    func proposals(for studyId: UUID) -> StoredStudyProposals? {
        stored.first { $0.studyId == studyId }
    }

    /// Persist a study's proposals. Throws: the caller must treat a failed
    /// write as "phase A did not happen" and let the next wake re-ask —
    /// never latch idempotency on an answer that is not on disk.
    func save(_ proposals: StoredStudyProposals) throws {
        stored.removeAll { $0.studyId == proposals.studyId }
        stored.append(proposals)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(proposals).write(to: url(for: proposals.studyId),
                                            options: .atomic)
    }

    // MARK: - Files

    private func url(for studyId: UUID) -> URL {
        directory.appendingPathComponent(
            "proposals-\(studyId.uuidString.lowercased()).json")
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        stored = files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> StoredStudyProposals? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(StoredStudyProposals.self, from: data)
            }
    }
}

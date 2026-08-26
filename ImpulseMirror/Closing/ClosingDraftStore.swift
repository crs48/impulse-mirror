import Foundation

/// Durable home for an in-progress closing (0083 WP6: resumable at every
/// step). One JSON file per study under Application Support — the
/// `ReviewStore` shape, with the same injectable directory for tests.
///
/// This is deliberately NOT the `ClosingSurvey` row (written once, whole, at
/// closing time — WP2's model doc) and NOT a UserDefaults latch (0065): a
/// draft is this device's half-finished flow, deleted the moment
/// `markClosingComplete` lands the real thing. A file that cannot be decoded
/// is treated as no draft — the user re-sorts, nothing crashes, and the file
/// is overwritten by the first fresh save.
final class ClosingDraftStore {
    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("closing-drafts", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory,
                                                 withIntermediateDirectories: true)
    }

    func load(studyID: UUID) -> ClosingDraft? {
        guard let data = try? Data(contentsOf: url(for: studyID)) else { return nil }
        return try? JSONDecoder().decode(ClosingDraft.self, from: data)
    }

    func save(_ draft: ClosingDraft, studyID: UUID) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(draft) else { return }
        try? data.write(to: url(for: studyID), options: .atomic)
    }

    func clear(studyID: UUID) {
        try? FileManager.default.removeItem(at: url(for: studyID))
    }

    private func url(for studyID: UUID) -> URL {
        directory.appendingPathComponent("\(studyID.uuidString.lowercased()).json")
    }
}

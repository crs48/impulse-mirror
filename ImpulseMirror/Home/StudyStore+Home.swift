import Foundation
import SwiftData

/// The home's read surface (0083 WP9) — in its own file so parallel
/// amendments to `Core/StudyStore.swift` never conflict (the WP6 pattern).
/// Queries only; every write still goes through the store's named methods.
extension StudyStore {
    /// The newest study whose report is on disk but not yet acknowledged —
    /// the study-complete card's subject (0082 finding 2). One at a time by
    /// construction: `archive(_:)` is the card's only exit, and a new study
    /// cannot start while one is live, so at most one study sits in
    /// `reportReady` per finished week.
    var newestAwaitingReport: Study? {
        let ready = StudyState.reportReady.rawValue
        var descriptor = FetchDescriptor<Study>(
            predicate: #Predicate { $0.state == ready },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? ctx.fetch(descriptor).first
    }

    /// Finished studies, newest first — the browse home's report archive.
    var archivedStudies: [Study] {
        let archived = StudyState.archived.rawValue
        let descriptor = FetchDescriptor<Study>(
            predicate: #Predicate { $0.state == archived },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? ctx.fetch(descriptor)) ?? []
    }

    /// One row by id — the home holds plain-data summaries and re-fetches
    /// only at the moment it acts (archive, closing).
    func study(id: UUID) -> Study? {
        var descriptor = FetchDescriptor<Study>(
            predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? ctx.fetch(descriptor).first
    }
}

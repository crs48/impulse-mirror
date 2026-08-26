import Foundation
import SwiftData

/// The closing flow's store surface (0083 WP6) — in its own file so WP5's
/// parallel amendments to `Core/StudyStore.swift` never conflict.
extension StudyStore {
    enum ClosingRefusal: Error, Equatable {
        case noSuchStudy(UUID)
    }

    /// **The closing-complete mark, consumed by WP5's wake.** "Closing
    /// complete" is `study.closingSurvey != nil` — this method is the only
    /// writer of that fact, and it writes the survey ONCE, WHOLE, in the
    /// frozen contract shapes (WP2's `ClosingSurvey` doc: a document, not
    /// live rows; in-progress state lives in `ClosingDraftStore`, never
    /// here). No wake logic on purpose: the `closingDue → reportReady`
    /// transition and the pipeline that follows it are WP5's
    /// (`WeeklyReviewWake.run` is the ONLY home of that sequence). Deliberate
    /// smallest surface — if WP5 lands a richer transition method, this
    /// becomes its data-writing half.
    ///
    /// Idempotent: finishing twice updates the one row rather than minting a
    /// second (a re-finish after a crash-between-save-and-dismiss must not
    /// duplicate).
    @discardableResult
    func markClosingComplete(studyId: UUID,
                             outcome: ClosingOutcome) throws -> ClosingSurvey {
        var descriptor = FetchDescriptor<Study>(
            predicate: #Predicate { $0.id == studyId })
        descriptor.fetchLimit = 1
        guard let study = try? ctx.fetch(descriptor).first else {
            throw ClosingRefusal.noSuchStudy(studyId)
        }
        let survey: ClosingSurvey
        if let existing = study.closingSurvey {
            survey = existing
        } else {
            survey = ClosingSurvey()
            ctx.insert(survey)
            survey.study = study
        }
        survey.sortOutcomes = outcome.sortOutcomes
        survey.anomalyAnswers = outcome.anomalyAnswers
        survey.intention = outcome.intention?.text
        survey.intentionDoor = outcome.intention?.doorId
        survey.shareCardQuoteId = outcome.shareCardQuoteId
        try ctx.save()
        return survey
    }
}

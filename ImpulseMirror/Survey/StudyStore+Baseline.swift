import Foundation
import SwiftData

/// The baseline survey's store surface (0083 WP6) — deliberately in its own
/// file so WP5's parallel amendments to `Core/StudyStore.swift` never
/// conflict. Views write models only through this API (the WP6 file-surface
/// rule); the survey UI reaches it via `BaselineSurveyPersisting`.
extension StudyStore {
    /// The row baseline answers land on: the study's own survey when a study
    /// is passed, otherwise the newest UNATTACHED row. Unattached rows are a
    /// designed state, not an accident — the funnel asks the baseline before
    /// purchase (0082 finding 3), and the study adopts the row when it starts.
    func baselineSurvey(for study: Study?) -> EntrySurvey? {
        if let study { return study.entrySurvey }
        var descriptor = FetchDescriptor<EntrySurvey>(
            predicate: #Predicate { $0.study == nil },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? ctx.fetch(descriptor).first
    }

    /// Persist one baseline answer, minting the survey row on first use.
    /// Slots are 0-based here and map onto `EntrySurvey`'s three flat slots;
    /// an empty `text` clears the slot (the question reads as unanswered
    /// again — `EntrySurvey.baselineAnswers` drops empty slots). Saves
    /// immediately: an answer survives force-quit the moment it commits.
    @discardableResult
    func recordBaselineAnswer(slot: Int, questionId: String, text: String,
                              inputMethod: String,
                              study: Study? = nil) throws -> EntrySurvey {
        guard (0..<3).contains(slot) else {
            throw BaselineRefusal.slotOutOfRange(slot)
        }
        let survey: EntrySurvey
        if let existing = baselineSurvey(for: study) {
            survey = existing
        } else {
            survey = EntrySurvey(study: study)
            ctx.insert(survey)
            survey.study = study
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer: String? = trimmed.isEmpty ? nil : trimmed
        let method: String? = answer == nil ? nil : inputMethod
        switch slot {
        case 0:
            survey.questionId1 = questionId
            survey.answer1 = answer
            survey.inputMethod1 = method
        case 1:
            survey.questionId2 = questionId
            survey.answer2 = answer
            survey.inputMethod2 = method
        default:
            survey.questionId3 = questionId
            survey.answer3 = answer
            survey.inputMethod3 = method
        }
        try ctx.save()
        return survey
    }

    enum BaselineRefusal: Error, Equatable {
        case slotOutOfRange(Int)
    }
}

/// The production conformance the survey view uses. Reads answers back by
/// QUESTION ID, not slot position, so a pack revision that reorders its
/// questions cannot resurrect an answer under the wrong card.
extension StudyStore: BaselineSurveyPersisting {
    func baselineAnswers(matching questionIds: [String]) -> [String?] {
        baselineAnswers(matching: questionIds, study: nil)
    }

    func recordBaselineAnswer(slot: Int, questionId: String, text: String,
                              inputMethod: String) {
        try? recordBaselineAnswer(slot: slot, questionId: questionId, text: text,
                                  inputMethod: inputMethod, study: nil)
    }

    func baselineAnswers(matching questionIds: [String],
                         study: Study?) -> [String?] {
        guard let survey = baselineSurvey(for: study) else {
            return [String?](repeating: nil, count: questionIds.count)
        }
        let stored: [(String?, String?)] = [(survey.questionId1, survey.answer1),
                                            (survey.questionId2, survey.answer2),
                                            (survey.questionId3, survey.answer3)]
        return questionIds.map { id in
            stored.first(where: { $0.0 == id })?.1 ?? nil
        }
    }
}

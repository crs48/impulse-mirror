import Foundation
import SwiftUI

/// What a finished closing flow hands back — exactly the fields
/// `ClosingSurvey` stores, in the frozen contract shapes. Nil means "this
/// part never happened": a skipped sort is a nil `sortOutcomes` (never an
/// empty dictionary — the renderer keys "a sort exists" on the field's
/// presence), zero answered questions is a nil `anomalyAnswers`, and a
/// closing where everything was skipped is a row of nils — complete, and
/// honestly empty.
struct ClosingOutcome: Equatable {
    var sortOutcomes: [String: WeekInstance.SortVerdict]?
    var anomalyAnswers: [WeekInstance.AnomalyAnswer]?
    var intention: WeekInstance.Intention?
    var shareCardQuoteId: UUID?
}

/// The resumable snapshot of an in-progress closing (0081: "Pause" persists
/// progress; 0083 WP6: resumable at every step). A DRAFT, deliberately not
/// the `ClosingSurvey` row: WP2's model doc pins that row as written once,
/// whole, at closing time — so half a sort never masquerades as a finished
/// survey. Like a cooldown stamp (0065's deliberate device-local
/// counterexample), a draft is this device's half-typed state, not a fact
/// about the week; `ClosingDraftStore` owns its file.
struct ClosingDraft: Codable, Equatable {
    enum StepKey: String, Codable {
        case intro, sort, questions, quotePick, intention
    }

    var step: StepKey = .intro
    var sortSteps: [SortStep] = []
    var sortSkipped = false
    var questionIndex = 0
    var answers: [WeekInstance.AnomalyAnswer] = []
    var shareCardQuoteId: UUID?
    var intentionText: String = ""
    var intentionDoorId: String?
}

/// The closing flow's state machine (0083 WP6), factored out of the views so
/// every transition — the design order intro → sort → questions → pick →
/// intention (0081) plus D3's quote pick — is pure-logic testable. Views
/// render it; `snapshot()` is the draft; `outcome()` is the frozen result.
@MainActor
@Observable
final class ClosingFlowModel {
    enum Step: Equatable {
        case intro
        case sort
        case questions
        case quotePick
        case intention
        case finished
    }

    let context: ClosingContext
    private(set) var step: Step = .intro

    // Sort.
    private(set) var sortSteps: [SortStep] = []
    private(set) var sortSkipped = false

    // Questions.
    private(set) var questionIndex = 0
    private(set) var answers: [WeekInstance.AnomalyAnswer] = []
    var questionDraft = ""
    private var questionUsedVoice = false
    private var questionUsedKeyboard = false

    // Quote pick (D3).
    private(set) var shareCardQuoteId: UUID?

    // Intention.
    var intentionText = ""
    private(set) var intentionDoorId: WeekInstance.DoorID?

    /// Called after every mutation with the fresh draft — the host persists
    /// it, which is the whole force-quit story.
    var onDraftChanged: (ClosingDraft) -> Void = { _ in }

    init(context: ClosingContext, draft: ClosingDraft? = nil) {
        self.context = context
        guard let draft else {
            step = context.units.isEmpty ? firstStepAfterSort() : .intro
            return
        }
        sortSteps = draft.sortSteps.filter { stepped in
            context.units.contains { $0.id == stepped.unitID }
        }
        sortSkipped = draft.sortSkipped
        answers = draft.answers
        questionIndex = min(draft.questionIndex, context.questions.count)
        shareCardQuoteId = draft.shareCardQuoteId
        intentionText = draft.intentionText
        intentionDoorId = draft.intentionDoorId
            .flatMap(WeekInstance.DoorID.init(rawValue:))
        switch draft.step {
        case .intro:     step = context.units.isEmpty ? firstStepAfterSort() : .intro
        case .sort:      step = sortIsComplete ? firstStepAfterSort() : .sort
        case .questions:
            step = questionIndex >= context.questions.count
                ? firstStepAfterQuestions() : .questions
        case .quotePick: step = context.quoteOptions.isEmpty ? .intention : .quotePick
        case .intention: step = .intention
        }
    }

    // MARK: - Sort

    var currentUnitIndex: Int { sortSteps.count }
    var currentUnit: SortUnit? {
        context.units.indices.contains(currentUnitIndex)
            ? context.units[currentUnitIndex] : nil
    }
    var sortIsComplete: Bool { sortSteps.count >= context.units.count }
    /// The toast's content: the last verdict, undoable (board 2c).
    var lastSortStep: (unit: SortUnit, verdict: WeekInstance.SortVerdict)? {
        guard let last = sortSteps.last,
              let unit = context.units.first(where: { $0.id == last.unitID })
        else { return nil }
        return (unit, last.verdict)
    }

    func startSorting() {
        guard step == .intro else { return }
        step = context.units.isEmpty ? firstStepAfterSort() : .sort
        draftChanged()
    }

    /// The intro's Skip: no sort this week. The outcome carries nil, the
    /// report renders the unsorted variant (0081 validation 4).
    func skipSort() {
        guard step == .intro || step == .sort else { return }
        sortSkipped = true
        sortSteps = []
        step = firstStepAfterSort()
        draftChanged()
    }

    func applyVerdict(_ verdict: WeekInstance.SortVerdict) {
        guard step == .sort, let unit = currentUnit else { return }
        sortSteps.append(SortStep(unitID: unit.id, verdict: verdict))
        if sortIsComplete { step = firstStepAfterSort() }
        draftChanged()
    }

    /// Board 2b/2c: the arrow button and the toast's Undo are the same act —
    /// pop the last verdict and stand back on that pile.
    func undoLastVerdict() {
        guard !sortSteps.isEmpty else { return }
        sortSteps.removeLast()
        if step != .sort { step = .sort }
        draftChanged()
    }

    // MARK: - Questions (≤3, each skippable)

    var currentQuestion: ClosingQuestion? {
        context.questions.indices.contains(questionIndex)
            ? context.questions[questionIndex] : nil
    }

    func noteQuestionVoiceContribution() { questionUsedVoice = true }
    func noteQuestionKeyboardContribution() { questionUsedKeyboard = true }

    /// Commit the current answer verbatim and advance. An empty draft is a
    /// skip: skipped questions record NOTHING (0083 WP6) — no placeholder
    /// row, no empty string.
    func answerCurrentQuestion() {
        guard step == .questions, let question = currentQuestion else { return }
        let trimmed = questionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            answers.append(WeekInstance.AnomalyAnswer(detectorId: question.id,
                                                      text: trimmed))
        }
        advanceQuestion()
    }

    func skipCurrentQuestion() {
        guard step == .questions, currentQuestion != nil else { return }
        advanceQuestion()
    }

    private func advanceQuestion() {
        questionIndex += 1
        questionDraft = ""
        questionUsedVoice = false
        questionUsedKeyboard = false
        if currentQuestion == nil { step = firstStepAfterQuestions() }
        draftChanged()
    }

    // MARK: - Quote pick (D3)

    func pickQuote(_ id: UUID) {
        guard step == .quotePick else { return }
        shareCardQuoteId = shareCardQuoteId == id ? nil : id
        draftChanged()
    }

    func confirmQuotePick() {
        guard step == .quotePick else { return }
        step = .intention
        draftChanged()
    }

    func skipQuotePick() {
        guard step == .quotePick else { return }
        shareCardQuoteId = nil
        step = .intention
        draftChanged()
    }

    // MARK: - Intention

    /// Tapping a door chip seeds the text with its label (still editable —
    /// the door stays the seed either way, which is what
    /// `intention.door_id` records). Tapping the selected chip clears it.
    func chooseIntention(_ option: IntentionOption) {
        guard step == .intention else { return }
        if intentionDoorId == option.doorID, intentionText == option.label {
            intentionDoorId = nil
            intentionText = ""
        } else {
            intentionDoorId = option.doorID
            intentionText = option.label
        }
        draftChanged()
    }

    /// Typing over a seeded label keeps the seed; typing from scratch has no
    /// door. Clearing the text drops the seed too.
    func intentionTextEdited() {
        let trimmed = intentionText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { intentionDoorId = nil }
        draftChanged()
    }

    // MARK: - Finish

    /// "Finish & Build My Report": assemble the outcome in the frozen shapes.
    /// The HOST persists it (`StudyStore.markClosingComplete`) and clears the
    /// draft; this model only reports.
    func finish() -> ClosingOutcome {
        step = .finished
        let outcomes = SortEngine.outcomes(units: context.units, steps: sortSteps)
        let trimmedIntention = intentionText.trimmingCharacters(in: .whitespacesAndNewlines)
        return ClosingOutcome(
            sortOutcomes: outcomes.isEmpty ? nil : outcomes,
            anomalyAnswers: answers.isEmpty ? nil : answers,
            intention: trimmedIntention.isEmpty
                ? nil
                : WeekInstance.Intention(text: trimmedIntention, doorId: intentionDoorId),
            shareCardQuoteId: shareCardQuoteId)
    }

    // MARK: - Draft

    func snapshot() -> ClosingDraft {
        let key: ClosingDraft.StepKey
        switch step {
        case .intro:               key = .intro
        case .sort:                key = .sort
        case .questions:           key = .questions
        case .quotePick:           key = .quotePick
        case .intention, .finished: key = .intention
        }
        return ClosingDraft(step: key,
                            sortSteps: sortSteps,
                            sortSkipped: sortSkipped,
                            questionIndex: questionIndex,
                            answers: answers,
                            shareCardQuoteId: shareCardQuoteId,
                            intentionText: intentionText,
                            intentionDoorId: intentionDoorId?.rawValue)
    }

    private func draftChanged() { onDraftChanged(snapshot()) }

    // MARK: - Step skipping (empty stages fall through)

    private func firstStepAfterSort() -> Step {
        context.questions.isEmpty ? firstStepAfterQuestions() : .questions
    }

    private func firstStepAfterQuestions() -> Step {
        context.quoteOptions.isEmpty ? .intention : .quotePick
    }
}

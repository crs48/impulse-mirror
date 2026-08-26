import Foundation
import SwiftUI

/// One pack-authored baseline question (0082 screens 1f/1g), handed to the
/// survey as DATA. WP6 never loads packs: WP8 (the funnel) resolves the
/// family + overlay and passes the three questions in, which is also what
/// keeps this view previewable from fixtures alone.
struct BaselineQuestion: Equatable, Identifiable, Codable, Sendable {
    /// The pack question id (`EntrySurvey.questionIdN`,
    /// `WeekInstance.BaselineAnswer.questionId`).
    var id: String
    /// May carry the pack's `{app}` slot; `resolvedText` fills it, so a brace
    /// can never reach the screen (the slot-leak rule).
    var text: String

    func resolvedText(appName: String) -> String {
        text.replacingOccurrences(of: "{app}", with: appName)
    }
}

/// Where committed baseline answers go. `StudyStore` is the production
/// conformer (`StudyStore+Baseline.swift`); previews pass nil and tests pass
/// a spy. A protocol rather than the store itself so every screen stays
/// previewable without a container (0083 WP6 DoD).
@MainActor
protocol BaselineSurveyPersisting: AnyObject {
    /// Answers already on record for these question ids, by slot (0-based,
    /// aligned with the questions array) — how a force-quit survey resumes.
    func baselineAnswers(matching questionIds: [String]) -> [String?]
    /// Persist one slot. An empty `text` clears the slot (the question
    /// becomes unanswered again); `inputMethod` is an `InputMethod` raw value.
    func recordBaselineAnswer(slot: Int, questionId: String, text: String,
                              inputMethod: String)
}

/// The survey's state, factored out of the view so commit/resume/skip are
/// pure-logic testable (0083 WP6: baseline persistence + resume).
@MainActor
@Observable
final class BaselineSurveyModel {
    let questions: [BaselineQuestion]
    let appName: String
    private weak var persistence: (any BaselineSurveyPersisting)?

    /// Committed answers by slot; nil = unanswered.
    private(set) var answers: [String?]
    /// The card being answered. Past cards show their committed words;
    /// upcoming cards are translucent (the 1f register).
    private(set) var activeIndex: Int
    /// The active card's in-progress text.
    var draft: String = ""

    // Provenance of the active draft (0071's truth table).
    private var usedVoice = false
    private var usedKeyboard = false

    init(questions: [BaselineQuestion], appName: String,
         persistence: (any BaselineSurveyPersisting)? = nil) {
        self.questions = questions
        self.appName = appName
        self.persistence = persistence
        let existing = persistence?.baselineAnswers(matching: questions.map(\.id))
            ?? [String?](repeating: nil, count: questions.count)
        var padded = existing
        if padded.count < questions.count {
            padded += [String?](repeating: nil, count: questions.count - padded.count)
        }
        let restored = Array(padded.prefix(questions.count))
        // Resume at the first unanswered question; a fully-answered survey
        // re-opens on its last card so Done is one tap away.
        let index = restored.firstIndex(where: { $0 == nil })
            ?? max(0, questions.count - 1)
        answers = restored
        activeIndex = index
        draft = restored.indices.contains(index) ? (restored[index] ?? "") : ""
    }

    var isComplete: Bool { activeIndex >= questions.count }
    var isLastQuestion: Bool { activeIndex == questions.count - 1 }

    func noteVoiceContribution() { usedVoice = true }
    func noteKeyboardContribution() { usedKeyboard = true }

    /// Commit the active draft (possibly empty — the survey never blocks) and
    /// advance. Persists immediately, which is the whole force-quit story:
    /// answered questions are on disk before the next card shows.
    func commitAndAdvance() {
        guard activeIndex < questions.count else { return }
        let question = questions[activeIndex]
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        answers[activeIndex] = trimmed.isEmpty ? nil : trimmed
        let method = InputMethod.resolve(voice: usedVoice, keyboard: usedKeyboard,
                                         guided: false).rawValue
        persistence?.recordBaselineAnswer(slot: activeIndex, questionId: question.id,
                                          text: trimmed, inputMethod: method)
        activeIndex += 1
        usedVoice = false
        usedKeyboard = false
        draft = activeIndex < questions.count ? (answers[activeIndex] ?? "") : ""
    }
}

/// The baseline survey (0082 screens 1f/1g): three pack-authored free-text
/// questions, one card active at a time, speak-or-type, skippable ("Later"),
/// resumable. Embedded by WP8's funnel — the eyebrow is injectable so the
/// funnel can stamp "STEP 3 OF 5 · BASELINE" over the default.
struct BaselineSurveyView: View {
    @State private var model: BaselineSurveyModel
    var eyebrow: String
    /// The funnel stamps its gold step counter over the default register
    /// (0083 WP8 — the boards' 1f eyebrow is the accent gold); standalone
    /// hosts keep the quiet default.
    var eyebrowTint: Color
    var onComplete: () -> Void
    var onLater: () -> Void

    init(questions: [BaselineQuestion], appName: String,
         persistence: (any BaselineSurveyPersisting)? = nil,
         eyebrow: String = SurveyCopy.baselineEyebrow,
         eyebrowTint: Color = Tokens.textSecondary,
         onComplete: @escaping () -> Void = {},
         onLater: @escaping () -> Void = {}) {
        _model = State(initialValue: BaselineSurveyModel(
            questions: questions, appName: appName, persistence: persistence))
        self.eyebrow = eyebrow
        self.eyebrowTint = eyebrowTint
        self.onComplete = onComplete
        self.onLater = onLater
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button(SurveyCopy.later) { onLater() }
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, Tokens.gutter)

            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.m) {
                    SurveyEyebrow(text: eyebrow, tint: eyebrowTint)
                    Text(SurveyCopy.baselineTitle)
                        .font(.amHeadline)
                        .foregroundStyle(Tokens.textPrimary)
                    Text(SurveyCopy.baselineSubtitle(appName: model.appName))
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)

                    ForEach(Array(model.questions.enumerated()), id: \.element.id) { index, question in
                        questionCard(index: index, question: question)
                    }
                }
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.s)
                .padding(.bottom, Tokens.Space.l)
            }

            PageDots(count: model.questions.count,
                     current: min(model.activeIndex, max(0, model.questions.count - 1)))
                .frame(maxWidth: .infinity)
                .padding(.bottom, Tokens.Space.m)

            ActionStack {
                PrimaryAction(model.isLastQuestion || model.isComplete
                              ? SurveyCopy.doneTitle : SurveyCopy.continueTitle) {
                    if model.isComplete {
                        onComplete()
                    } else {
                        model.commitAndAdvance()
                        if model.isComplete { onComplete() }
                    }
                }
            }
        }
        .background(Tokens.surface.ignoresSafeArea())
    }

    @ViewBuilder
    private func questionCard(index: Int, question: BaselineQuestion) -> some View {
        let resolved = question.resolvedText(appName: model.appName)
        if index == model.activeIndex {
            // The active card: raised white, numbered, with the answer field.
            Card {
                VStack(alignment: .leading, spacing: Tokens.Space.m) {
                    numberedQuestion(index: index, text: resolved, active: true)
                    SpeakOrTypeField(text: $model.draft,
                                     onVoiceContribution: model.noteVoiceContribution,
                                     onKeyboardContribution: model.noteKeyboardContribution)
                }
                .padding(Tokens.Space.m)
            }
        } else {
            // Answered cards keep their words; upcoming cards sit translucent
            // under the active one (the 1f register).
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                numberedQuestion(index: index, text: resolved, active: false)
                if index < model.activeIndex, let answer = model.answers[index] {
                    Text(answer)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                }
            }
            .padding(Tokens.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                    .fill(Tokens.surfaceRaised.opacity(0.55))
            )
        }
    }

    private func numberedQuestion(index: Int, text: String, active: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s) {
            Text("\(index + 1)")
                .font(.amLabel)
                .foregroundStyle(active ? Tokens.textPrimary : Tokens.textTertiary)
            Text(text)
                .font(.amBody.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? Tokens.textPrimary : Tokens.textSecondary)
        }
    }
}

/// The small letter-spaced eyebrow every survey/closing screen opens with
/// (the boards' "WEEK 1 · CLOSING" register).
struct SurveyEyebrow: View {
    var text: String
    /// Quiet by default; the funnel passes its accent (see
    /// `BaselineSurveyView.eyebrowTint`).
    var tint: Color = Tokens.textSecondary

    var body: some View {
        Text(text)
            .font(.amCaption.weight(.bold))
            .kerning(1.4)
            .foregroundStyle(tint)
            .accessibilityAddTraits(.isHeader)
    }
}

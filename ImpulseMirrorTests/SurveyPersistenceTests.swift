import XCTest
import SwiftData
@testable import ImpulseMirror

/// The WP6 store surface: baseline answers persisting and resuming through
/// `EntrySurvey` (unattached rows allowed — pre-purchase baselines, 0082
/// finding 3), and `markClosingComplete` writing `ClosingSurvey` once,
/// whole, in the frozen contract shapes — decoded back through
/// `WeekInstance.Closing`/`WeekInstance.Sort` to prove the round trip.
/// Everything runs against an injected in-memory context (the
/// `StudyStoreTests` pattern).
@MainActor
final class SurveyPersistenceTests: XCTestCase {

    private var ctx: ModelContext!
    private var store: StudyStore!

    override func setUp() {
        super.setUp()
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        ctx = ModelContext(container)
        store = StudyStore(context: ctx)
    }

    private let questions = [
        BaselineQuestion(id: "close_feeling", text: "When you close {app}, how do you usually feel?"),
        BaselineQuestion(id: "hoping_to_find", text: "What do you go there hoping to find?"),
        BaselineQuestion(id: "one_change", text: "If this week changed one thing, what would it be?"),
    ]

    // MARK: - Baseline persistence + resume

    func testBaselineAnswersPersistUnattachedAndResume() throws {
        try store.recordBaselineAnswer(slot: 0, questionId: "close_feeling",
                                       text: "a little worse than when I opened it",
                                       inputMethod: "typed")
        try store.recordBaselineAnswer(slot: 1, questionId: "hoping_to_find",
                                       text: "people, I think", inputMethod: "spoken")

        // One row, unattached (pre-purchase), both answers on it.
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<EntrySurvey>()), 1)
        let survey = try XCTUnwrap(store.baselineSurvey(for: nil))
        XCTAssertNil(survey.study)
        XCTAssertEqual(survey.answer1, "a little worse than when I opened it")
        XCTAssertEqual(survey.inputMethod2, "spoken")

        // The force-quit story: a fresh model resumes at the first
        // unanswered question with the committed answers restored.
        let model = BaselineSurveyModel(questions: questions, appName: "Instagram",
                                        persistence: store)
        XCTAssertEqual(model.answers[0], "a little worse than when I opened it")
        XCTAssertEqual(model.answers[1], "people, I think")
        XCTAssertNil(model.answers[2])
        XCTAssertEqual(model.activeIndex, 2)
    }

    func testModelCommitWritesThroughTheStore() throws {
        let model = BaselineSurveyModel(questions: questions, appName: "Instagram",
                                        persistence: store)
        model.draft = "background noise, mostly"
        model.noteKeyboardContribution()
        model.commitAndAdvance()

        let survey = try XCTUnwrap(store.baselineSurvey(for: nil))
        XCTAssertEqual(survey.questionId1, "close_feeling")
        XCTAssertEqual(survey.answer1, "background noise, mostly")
        XCTAssertEqual(survey.inputMethod1, InputMethod.typed.rawValue)
        XCTAssertEqual(model.activeIndex, 1)

        // The contract view drops the unanswered slots.
        XCTAssertEqual(survey.baselineAnswers.map(\.questionId), ["close_feeling"])
    }

    func testEmptyCommitClearsTheSlot() throws {
        try store.recordBaselineAnswer(slot: 0, questionId: "close_feeling",
                                       text: "first words", inputMethod: "typed")
        try store.recordBaselineAnswer(slot: 0, questionId: "close_feeling",
                                       text: "   ", inputMethod: "typed")
        let survey = try XCTUnwrap(store.baselineSurvey(for: nil))
        XCTAssertNil(survey.answer1, "an empty commit un-answers the question")
        XCTAssertNil(survey.inputMethod1)
        XCTAssertTrue(survey.baselineAnswers.isEmpty)
    }

    func testAnswersMatchByQuestionIdNotSlot() throws {
        try store.recordBaselineAnswer(slot: 0, questionId: "hoping_to_find",
                                       text: "escape", inputMethod: "typed")
        // A reordered pack asks close_feeling first: the stored answer must
        // follow its question, not its slot.
        let answers = store.baselineAnswers(
            matching: ["close_feeling", "hoping_to_find", "one_change"])
        XCTAssertEqual(answers, [nil, "escape", nil])
    }

    func testStudyAttachedBaselineStaysWithItsStudy() throws {
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        let study = try store.start(target: target, packId: "instagram")

        try store.recordBaselineAnswer(slot: 0, questionId: "close_feeling",
                                       text: "attached words", inputMethod: "typed",
                                       study: study)
        XCTAssertEqual(study.entrySurvey?.answer1, "attached words")
        XCTAssertNil(store.baselineSurvey(for: nil),
                     "an attached survey is not the unattached row")
    }

    func testSlotOutOfRangeRefuses() {
        // `study:` spelled out so this resolves to the throwing store API,
        // not the `BaselineSurveyPersisting` wrapper (which swallows the
        // refusal — a fourth question simply never persists).
        XCTAssertThrowsError(try store.recordBaselineAnswer(
            slot: 3, questionId: "x", text: "y", inputMethod: "typed",
            study: nil)) { error in
            XCTAssertEqual(error as? StudyStore.BaselineRefusal, .slotOutOfRange(3))
        }
        XCTAssertEqual(try? ctx.fetchCount(FetchDescriptor<EntrySurvey>()), 0,
                       "the refusal minted nothing")
    }

    // MARK: - Closing completion (the frozen shapes)

    private func makeStudy() throws -> Study {
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        return try store.start(target: target, packId: "instagram")
    }

    func testMarkClosingCompleteWritesTheFrozenShapes() throws {
        let study = try makeStudy()
        let quote = UUID()
        let outcome = ClosingOutcome(
            sortOutcomes: ["gap": .less, "feeling-alone-late": .same, "share": .more],
            anomalyAnswers: [
                WeekInstance.AnomalyAnswer(detectorId: .quietDay,
                                           text: "Tuesday was the hike"),
                WeekInstance.AnomalyAnswer(detectorId: .clusterHourLink,
                                           text: "after Maya goes to bed"),
            ],
            intention: WeekInstance.Intention(text: "open it to post, not to compare",
                                              doorId: .windowHandoff),
            shareCardQuoteId: quote)

        try store.markClosingComplete(studyId: study.id, outcome: outcome)

        // Closing complete == the survey exists on the study (what WP5's
        // wake consumes).
        let survey = try XCTUnwrap(study.closingSurvey)

        // Decode back through the frozen contract types.
        let sort = WeekInstance.Sort(outcomes: try XCTUnwrap(survey.sortOutcomes))
        XCTAssertEqual(sort.outcomes["gap"], .less)
        XCTAssertEqual(sort.outcomes["share"], .more)

        let closing = WeekInstance.Closing(
            anomalyAnswers: survey.anomalyAnswers,
            intention: survey.intention.map {
                WeekInstance.Intention(text: $0, doorId: survey.intentionDoor)
            },
            shareCardQuoteId: survey.shareCardQuoteId)
        XCTAssertEqual(closing.anomalyAnswers?.map(\.detectorId),
                       [.quietDay, .clusterHourLink])
        XCTAssertEqual(closing.anomalyAnswers?.first?.text, "Tuesday was the hike",
                       "verbatim, never paraphrased")
        XCTAssertEqual(closing.intention?.doorId, .windowHandoff)
        XCTAssertEqual(closing.shareCardQuoteId, quote, "gate D3: the pick is recorded")

        // And through the wire decoder, byte-for-byte.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoded = try JSONDecoder().decode(WeekInstance.Closing.self,
                                               from: encoder.encode(closing))
        XCTAssertEqual(decoded, closing)
    }

    func testSkippedEverythingStoresHonestNils() throws {
        let study = try makeStudy()
        try store.markClosingComplete(studyId: study.id, outcome: ClosingOutcome())
        let survey = try XCTUnwrap(study.closingSurvey)
        XCTAssertNil(survey.sortOutcomes, "a skipped sort is nil, not {}")
        XCTAssertNil(survey.anomalyAnswers)
        XCTAssertNil(survey.intention)
        XCTAssertNil(survey.shareCardQuoteId)
    }

    func testMarkClosingCompleteIsIdempotent() throws {
        let study = try makeStudy()
        try store.markClosingComplete(
            studyId: study.id,
            outcome: ClosingOutcome(sortOutcomes: ["gap": .less]))
        try store.markClosingComplete(
            studyId: study.id,
            outcome: ClosingOutcome(sortOutcomes: ["gap": .more]))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<ClosingSurvey>()), 1,
                       "a re-finish updates the one row, never mints a second")
        XCTAssertEqual(study.closingSurvey?.sortOutcomes?["gap"], .more)
    }

    func testMarkClosingCompleteRefusesUnknownStudy() {
        XCTAssertThrowsError(try store.markClosingComplete(
            studyId: UUID(), outcome: ClosingOutcome())) { error in
            guard case StudyStore.ClosingRefusal.noSuchStudy = error else {
                return XCTFail("unexpected error: \(error)")
            }
        }
    }

    /// The full loop: a real sort of the dense fixture, finished through the
    /// model, persisted, and read back as the frozen shapes `StudyMetrics`
    /// can aggregate.
    func testEndToEndClosingRoundTrip() throws {
        var week = try StudyTestData.week("week_instagram_dense.json")
        let context = ClosingContext.build(week: week,
                                           templates: try StudyTestData.templates())
        let model = ClosingFlowModel(context: context)
        model.startSorting()
        while model.step == .sort { model.applyVerdict(.less) }
        while model.step == .questions {
            model.questionDraft = "an answer in my own words"
            model.answerCurrentQuestion()
        }
        if model.step == .quotePick {
            model.pickQuote(context.quoteOptions[0].id)
            model.confirmQuotePick()
        }
        model.intentionText = "open it to post, not to compare"
        model.intentionTextEdited()

        let study = try makeStudy()
        try store.markClosingComplete(studyId: study.id, outcome: model.finish())
        let survey = try XCTUnwrap(study.closingSurvey)

        week.sort = WeekInstance.Sort(outcomes: try XCTUnwrap(survey.sortOutcomes))
        let metrics = StudyMetrics(week: week)
        XCTAssertEqual(metrics.sort?.sortedTotal, 148)
        XCTAssertEqual(metrics.sort?.tallies[.less], 148)
        XCTAssertEqual(survey.anomalyAnswers?.count, context.questions.count)
        XCTAssertEqual(survey.shareCardQuoteId, context.quoteOptions.first?.id)
    }
}

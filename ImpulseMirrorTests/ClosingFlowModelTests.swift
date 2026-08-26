import XCTest
@testable import ImpulseMirror

/// The closing flow's state machine (0083 WP6): the design order intro →
/// sort → questions → quote pick → intention (0081), the ≤3 question cap
/// (gate D2 as answered for WP6), skip-records-nothing, the D3 quote pick,
/// undo, and draft resume at every step.
@MainActor
final class ClosingFlowModelTests: XCTestCase {

    private var context: ClosingContext!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let week = try StudyTestData.week("week_instagram_dense.json")
        context = ClosingContext.build(
            week: week,
            templates: try StudyTestData.templates(),
            intentionOptions: [
                IntentionOption(doorID: .windowHandoff, label: "Plan the laptop-close window"),
                IntentionOption(doorID: .noChangeKeepWatching, label: "Change nothing, keep watching"),
            ])
    }

    // MARK: - Context from the fixture

    func testContextCarriesTheFixture() {
        XCTAssertEqual(context.appName, "Instagram")
        XCTAssertEqual(context.reasonsCount, 148)
        XCTAssertEqual(context.units.count, 9)
        XCTAssertFalse(context.questions.isEmpty)
        XCTAssertLessThanOrEqual(context.questions.count, ClosingQuestion.cap)
        XCTAssertEqual(context.quoteOptions.count, 3, "quotes.top, verbatim")
        for option in context.quoteOptions {
            XCTAssertFalse(option.text.isEmpty)
            XCTAssertFalse(option.caption.isEmpty)
        }
    }

    /// Gate D2 as answered for WP6: the cap is three even when more
    /// detectors fire, and a finding whose template cannot fill is dropped,
    /// never padded (slot-or-die).
    func testQuestionCapAndSlotOrDie() throws {
        let fill = SlotFill(templateID: "question.cluster_dominates",
                            slots: ["cluster_label": "Filling a gap"])
        let observation = SlotFill(
            templateID: "anomalies.observed.cluster_dominates",
            slots: ["cluster_label": "Filling a gap", "cluster_count": "41",
                    "logged_total": "148"])
        func finding(_ id: WeekInstance.DetectorID) -> DetectorFinding {
            DetectorFinding(id: id, strength: 2, observation: observation, question: fill)
        }
        let four: [DetectorFinding] = [
            finding(.spikeDay), finding(.quietDay), finding(.lateNight),
            finding(.clusterDominates),
        ]
        let questions = ClosingQuestion.build(from: four,
                                              templates: try StudyTestData.templates())
        XCTAssertEqual(questions.count, 3, "cap 3, strongest first")
        XCTAssertEqual(questions.map(\.id), [.spikeDay, .quietDay, .lateNight])

        let broken = DetectorFinding(
            id: .clusterHourLink, strength: 9,
            observation: SlotFill(templateID: "no.such.template", slots: [:]),
            question: fill)
        let survivors = ClosingQuestion.build(from: [broken, finding(.spikeDay)],
                                              templates: try StudyTestData.templates())
        XCTAssertEqual(survivors.map(\.id), [.spikeDay],
                       "an unfillable finding is dropped, never padded")
    }

    // MARK: - The design order

    func testHappyPathWalksDesignOrder() {
        let model = ClosingFlowModel(context: context)
        XCTAssertEqual(model.step, .intro)

        model.startSorting()
        XCTAssertEqual(model.step, .sort)
        while model.step == .sort { model.applyVerdict(.less) }
        XCTAssertEqual(model.step, .questions,
                       "sort ends straight into the questions (design order)")

        model.questionDraft = "Tuesday was the hike"
        model.answerCurrentQuestion()
        while model.step == .questions { model.skipCurrentQuestion() }
        XCTAssertEqual(model.step, .quotePick)

        let pick = context.quoteOptions[1].id
        model.pickQuote(pick)
        model.confirmQuotePick()
        XCTAssertEqual(model.step, .intention)

        model.chooseIntention(context.intentionOptions[0])
        let outcome = model.finish()

        XCTAssertEqual(outcome.sortOutcomes?.count, 9)
        XCTAssertEqual(outcome.sortOutcomes?["gap"], .less)
        XCTAssertEqual(outcome.anomalyAnswers?.count, 1)
        XCTAssertEqual(outcome.anomalyAnswers?.first?.text, "Tuesday was the hike")
        XCTAssertEqual(outcome.shareCardQuoteId, pick, "gate D3: the user's pick")
        XCTAssertEqual(outcome.intention?.doorId, .windowHandoff)
        XCTAssertEqual(outcome.intention?.text, "Plan the laptop-close window")
    }

    func testSkippingEverythingYieldsHonestNils() {
        let model = ClosingFlowModel(context: context)
        model.skipSort()
        XCTAssertEqual(model.step, .questions)
        while model.step == .questions { model.skipCurrentQuestion() }
        model.skipQuotePick()
        let outcome = model.finish()

        XCTAssertNil(outcome.sortOutcomes,
                     "a skipped sort is nil, never an empty dictionary")
        XCTAssertNil(outcome.anomalyAnswers, "skipped questions record nothing")
        XCTAssertNil(outcome.intention)
        XCTAssertNil(outcome.shareCardQuoteId)
    }

    func testEmptyAnswerIsASkip() {
        let model = ClosingFlowModel(context: context)
        model.skipSort()
        model.questionDraft = "   \n"
        model.answerCurrentQuestion()
        XCTAssertTrue(model.answers.isEmpty, "whitespace commits nothing")
        XCTAssertEqual(model.questionIndex, 1, "but the flow advances")
    }

    // MARK: - Undo (board 2c)

    func testUndoPopsTheLastVerdictAndStandsBackOnThatPile() {
        let model = ClosingFlowModel(context: context)
        model.startSorting()
        model.applyVerdict(.less)
        model.applyVerdict(.more)
        XCTAssertEqual(model.currentUnitIndex, 2)
        XCTAssertEqual(model.lastSortStep?.unit.id, context.units[1].id)
        XCTAssertEqual(model.lastSortStep?.verdict, .more)

        model.undoLastVerdict()
        XCTAssertEqual(model.currentUnitIndex, 1)
        XCTAssertEqual(model.lastSortStep?.verdict, .less)

        model.undoLastVerdict()
        XCTAssertNil(model.lastSortStep)
        model.undoLastVerdict()   // nothing left; harmless
        XCTAssertEqual(model.currentUnitIndex, 0)
    }

    /// Undoing the FINAL verdict pulls the flow back out of the questions
    /// into the sort — the last pile is judgable again.
    func testUndoAfterSortCompletionReturnsToSort() {
        let model = ClosingFlowModel(context: context)
        model.startSorting()
        while model.step == .sort { model.applyVerdict(.same) }
        XCTAssertEqual(model.step, .questions)
        model.undoLastVerdict()
        XCTAssertEqual(model.step, .sort)
        XCTAssertEqual(model.currentUnitIndex, context.units.count - 1)
    }

    // MARK: - Intention seeding

    func testIntentionChipSeedsAndClears() {
        let model = ClosingFlowModel(context: context)
        model.skipSort()
        while model.step == .questions { model.skipCurrentQuestion() }
        model.skipQuotePick()

        let door = context.intentionOptions[0]
        model.chooseIntention(door)
        XCTAssertEqual(model.intentionText, door.label)
        model.chooseIntention(door)   // toggle off
        XCTAssertTrue(model.intentionText.isEmpty)

        model.chooseIntention(door)
        model.intentionText = "open it to post, not to compare"
        model.intentionTextEdited()
        let outcome = model.finish()
        XCTAssertEqual(outcome.intention?.text, "open it to post, not to compare")
        XCTAssertEqual(outcome.intention?.doorId, .windowHandoff,
                       "editing a seeded label keeps the seed")
    }

    func testFreeTextIntentionCarriesNoDoor() {
        let model = ClosingFlowModel(context: context)
        model.skipSort()
        while model.step == .questions { model.skipCurrentQuestion() }
        model.skipQuotePick()
        model.intentionText = "draft first, ask second"
        model.intentionTextEdited()
        let outcome = model.finish()
        XCTAssertEqual(outcome.intention?.text, "draft first, ask second")
        XCTAssertNil(outcome.intention?.doorId)
    }

    // MARK: - Draft resume (force-quit at every step)

    func testDraftRoundTripsAtEveryStep() throws {
        let model = ClosingFlowModel(context: context)
        var lastDraft: ClosingDraft?
        model.onDraftChanged = { lastDraft = $0 }

        // Mid-sort.
        model.startSorting()
        model.applyVerdict(.less)
        model.applyVerdict(.same)
        var resumed = ClosingFlowModel(context: context, draft: try XCTUnwrap(lastDraft))
        XCTAssertEqual(resumed.step, .sort)
        XCTAssertEqual(resumed.currentUnitIndex, 2)
        XCTAssertEqual(resumed.sortSteps, model.sortSteps)

        // Mid-questions.
        while model.step == .sort { model.applyVerdict(.less) }
        model.questionDraft = "the hike"
        model.answerCurrentQuestion()
        resumed = ClosingFlowModel(context: context, draft: try XCTUnwrap(lastDraft))
        XCTAssertEqual(resumed.step, context.questions.count > 1 ? .questions : .quotePick)
        XCTAssertEqual(resumed.answers.map(\.text), ["the hike"])

        // Quote pick.
        while model.step == .questions { model.skipCurrentQuestion() }
        let pick = context.quoteOptions[0].id
        model.pickQuote(pick)
        resumed = ClosingFlowModel(context: context, draft: try XCTUnwrap(lastDraft))
        XCTAssertEqual(resumed.step, .quotePick)
        XCTAssertEqual(resumed.shareCardQuoteId, pick)

        // Intention.
        model.confirmQuotePick()
        model.chooseIntention(context.intentionOptions[1])
        resumed = ClosingFlowModel(context: context, draft: try XCTUnwrap(lastDraft))
        XCTAssertEqual(resumed.step, .intention)
        let outcome = resumed.finish()
        XCTAssertEqual(outcome.shareCardQuoteId, pick)
        XCTAssertEqual(outcome.intention?.doorId, .noChangeKeepWatching)
        XCTAssertEqual(outcome.sortOutcomes?.count, 9,
                       "the whole sort survived the round trips")
    }

    /// A draft whose unit ids no longer exist (a re-classified week) drops
    /// the strays instead of desynchronizing the index.
    func testDraftWithUnknownUnitsResumesCleanly() {
        var draft = ClosingDraft()
        draft.step = .sort
        draft.sortSteps = [SortStep(unitID: "gone-pile", verdict: .less),
                           SortStep(unitID: context.units[0].id, verdict: .more)]
        let model = ClosingFlowModel(context: context, draft: draft)
        XCTAssertEqual(model.sortSteps.count, 1)
        XCTAssertEqual(model.currentUnitIndex, 1)
    }

    func testDraftStorePersistsAndClears() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("closing-draft-tests-\(UUID().uuidString)")
        let store = ClosingDraftStore(directory: dir)
        let studyID = UUID()
        XCTAssertNil(store.load(studyID: studyID))

        var draft = ClosingDraft()
        draft.step = .quotePick
        draft.sortSteps = [SortStep(unitID: "gap", verdict: .less)]
        draft.answers = [WeekInstance.AnomalyAnswer(detectorId: .quietDay,
                                                    text: "the hike")]
        store.save(draft, studyID: studyID)
        XCTAssertEqual(store.load(studyID: studyID), draft)

        // A corrupt file reads as no draft, never a crash.
        let url = dir.appendingPathComponent("\(studyID.uuidString.lowercased()).json")
        try Data("not json".utf8).write(to: url)
        XCTAssertNil(store.load(studyID: studyID))

        store.save(draft, studyID: studyID)
        store.clear(studyID: studyID)
        XCTAssertNil(store.load(studyID: studyID))
    }
}

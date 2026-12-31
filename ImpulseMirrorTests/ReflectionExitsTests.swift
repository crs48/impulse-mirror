import XCTest
import SwiftUI
import SwiftData
@testable import ImpulseMirror

/// The reflection screen has no close button (0094). These are the tests that
/// nobody can be left stuck on it, and that walking away closes only what has
/// nothing in it.
final class ReflectionExitsTests: XCTestCase {

    private typealias Occasion = ReflectionExits.Occasion

    /// Every combination of everything the screen can be, reachable or not.
    /// A rule that holds here needs no argument about which states are real.
    private var everyState: [ReflectionExits] {
        var states: [ReflectionExits] = []
        for occasion in Occasion.allCases {
            for bits in 0..<(1 << 10) {
                func on(_ bit: Int) -> Bool { bits & (1 << bit) != 0 }
                states.append(ReflectionExits(
                    occasion: occasion, startedFromMirror: on(0),
                    showsField: on(1), isRecording: on(2), isTranscribing: on(3),
                    isSaved: on(4), openFailed: on(5),
                    hasAnswer: on(6), wasSeen: on(7), isOpeningApp: on(8)))
                states[states.count - 1].isSlow = on(9)
            }
        }
        return states
    }

    // MARK: - Under the question

    func testAnIdleQuestionOffersItsOwnWayOut() {
        XCTAssertEqual(ReflectionExits(occasion: .opening).action, .skipAndOpen)
        XCTAssertEqual(ReflectionExits(occasion: .noAddress).action, .skip)
        XCTAssertEqual(ReflectionExits(occasion: .journal).action, .cancel)
        XCTAssertEqual(ReflectionExits(occasion: .afterClosing).action, .skip,
                       "it used to show nothing, and leave by the close button")
    }

    /// With the field up, the way on is Save, even with nothing typed. While
    /// the microphone is on it stands there inert.
    func testTheFieldAlwaysOffersSave() {
        for state in everyState where state.showsField && !state.isTranscribing {
            XCTAssertEqual(state.action, .save(enabled: !state.isRecording))
        }
    }

    /// The only states with nothing to press, and both end: the recording's
    /// own disc stops it, and its words are given a few seconds.
    func testOnlyARecordingAndItsWordsLeaveTheSlotBlank() {
        for state in everyState where state.action == .blank {
            XCTAssertTrue(state.isTranscribing ? !state.isSlow
                                               : state.isRecording && !state.showsField, "\(state)")
        }
    }

    /// The first recording on a phone can wait minutes for a speech model.
    /// Nobody has to stand there for it, whatever else is on the screen.
    func testASlowTranscriptionOffersAWayOn() {
        XCTAssertEqual(ReflectionExits(occasion: .opening, isTranscribing: true,
                                       isSlow: true).action, .open)
        for occasion in [Occasion.noAddress, .journal, .afterClosing] {
            XCTAssertEqual(ReflectionExits(occasion: occasion, isTranscribing: true,
                                           isSlow: true).action, .done)
        }
        for state in everyState where state.isTranscribing && state.isSlow {
            XCTAssertEqual(state.action, state.ending, "\(state)")
        }
    }

    /// "Skip & Open" is a promise to open something. It is made on the way into
    /// an app we have an address for and nowhere else: never to someone who
    /// came to write, or who just put the app down.
    func testOnlyAnAppWeCanOpenIsEverOffered() {
        for state in everyState where state.occasion != .opening {
            XCTAssertNotEqual(state.action, .skipAndOpen, "\(state)")
            XCTAssertNotEqual(state.action, .open, "\(state)")
            XCTAssertEqual(state.ending, .done, "\(state)")
        }
    }

    // MARK: - On the confirmation

    func testTheConfirmationOpensTheAppOrIsDone() {
        XCTAssertEqual(ReflectionExits(occasion: .opening).ending, .open)
        for occasion in [Occasion.noAddress, .journal, .afterClosing] {
            XCTAssertEqual(ReflectionExits(occasion: occasion).ending, .done)
        }
    }

    /// The button that just failed must not be the only one left.
    func testAFailedOpenIsDone() {
        for state in everyState where state.openFailed {
            XCTAssertEqual(state.ending, .done)
        }
    }

    /// Asked just before midnight and answered just after it, or not about a
    /// reach at all: there is nothing to count, and "0 times today" would be
    /// wrong.
    func testTheConfirmationCountsOnlyReachesOfToday() {
        for occasion in Occasion.allCases {
            let exits = ReflectionExits(occasion: occasion)
            XCTAssertFalse(exits.counts(reachesToday: 0))
            XCTAssertEqual(exits.counts(reachesToday: 1), occasion.isReach)
        }
    }

    /// The mirror they came from is still underneath, and the link would push
    /// a second copy on top of it.
    func testNoLinkBackToTheMirrorTheyCameFrom() {
        XCTAssertTrue(ReflectionExits(occasion: .opening).offersMirror)
        XCTAssertFalse(ReflectionExits(occasion: .journal, startedFromMirror: true).offersMirror)
    }

    // MARK: - Tap to type

    func testOnlyTheIdleScreenTypesOnATap() {
        XCTAssertTrue(ReflectionExits(occasion: .opening).typesOnTap)
        for state in everyState where state.typesOnTap {
            XCTAssertFalse(state.isRecording || state.isTranscribing, "\(state)")
            XCTAssertFalse(state.isSaved, "\(state)")
            XCTAssertFalse(state.showsField, "the field is up, or the drawer is: \(state)")
        }
    }

    // MARK: - Walking away

    func testLeavingClosesAnUntouchedQuestion() {
        for occasion in Occasion.allCases {
            XCTAssertTrue(ReflectionExits(occasion: occasion, wasSeen: true).closesOnLeaving)
            XCTAssertTrue(ReflectionExits(occasion: occasion, showsField: true,
                                          wasSeen: true).closesOnLeaving,
                          "a raised keyboard with nothing typed is still nothing")
        }
    }

    /// The confirmation has said what it had to, a failed open included: they
    /// have read the note by the time they leave it.
    func testLeavingClosesASavedOne() {
        for state in everyState where state.isSaved && state.wasSeen && !state.isOpeningApp {
            XCTAssertTrue(state.closesOnLeaving, "\(state)")
        }
    }

    func testLeavingKeepsAnythingTheyGaveIt() {
        for state in everyState where !state.isSaved {
            guard state.hasAnswer || state.isRecording || state.isTranscribing else { continue }
            XCTAssertFalse(state.closesOnLeaving, "\(state)")
        }
    }

    /// The question arrives while the scene is still coming forward, so the
    /// first background it hears of can be the one it was born in.
    func testAQuestionNobodySawIsNotClosed() {
        for state in everyState where !state.wasSeen {
            XCTAssertFalse(state.closesOnLeaving, "\(state)")
        }
    }

    /// Opening the app sends us to the background too, and if it fails there
    /// is still a note to show.
    func testOpeningTheAppIsNotLeaving() {
        for state in everyState where state.isOpeningApp {
            XCTAssertFalse(state.closesOnLeaving, "\(state)")
        }
    }

    // MARK: - The words

    /// Title Case, because every one of these can stand in the primary slot,
    /// and no em dashes.
    func testTheButtonsKeepTheHouseStyle() {
        let actions: [ReflectionExits.Action] = [.skipAndOpen, .skip, .cancel, .open, .done,
                                                 .save(enabled: true), .save(enabled: false)]
        for title in actions.map({ $0.title(app: "Reddit") }) {
            XCTAssertFalse(title.isEmpty)
            XCTAssertFalse(title.contains("\u{2014}"), "em dash in: \(title)")
            for word in title.split(separator: " ") where word != "&" {
                XCTAssertTrue(word.first?.isUppercase == true, "not Title Case: \(title)")
            }
        }
    }
}

#if canImport(UIKit)
import UIKit

/// The same promises, kept by the real screen: it stands in a window, and the
/// test supplies the scene's comings and goings.
@MainActor
final class LeavingTheReflectionTests: XCTestCase {

    private struct Question: Identifiable {
        let id = UUID()
        let target: Target
        let surface: Surface
        /// A reach that was there first, for the screen to write on.
        var adopted: Reach?
        var step: QuickReflectionView.PreviewStep?
    }

    /// Answers with the name of the file it records into, or nil.
    private typealias Microphone = @MainActor () async -> String?

    /// One reflection on screen, and what became of it.
    private final class Standing: ObservableObject {
        @Published var phase: ScenePhase
        @Published var question: Question
        @Published var closes = 0
        /// What iOS has been asked to open and not yet answered.
        var answers: [(Bool) -> Void] = []
        /// Recordings waiting to be told what was said in them.
        var transcripts: [(String?) -> Void] = []
        /// Recordings iOS keeps the app awake for, and all there have been.
        var held = 0
        var holds = 0
        var openMicrophone: Microphone = Standing.opensAtOnce
        static let opensAtOnce: Microphone = {
            JournalRecorder.shared.isRecording = true
            return "\(UUID().uuidString).m4a"
        }
        /// The part of the screen the question gets, and how much it took.
        var room: CGSize?
        var took = CGSize.zero
        var hoursLater = 0.0
        let ctx: ModelContext
        var window: UIWindow?

        init(phase: ScenePhase, ctx: ModelContext, question: Question) {
            self.phase = phase
            self.ctx = ctx
            self.question = question
        }

        var target: Target { question.target }
        var reaches: [Reach] { (try? ctx.fetch(FetchDescriptor<Reach>())) ?? [] }
        var words: String? { reaches.first?.reflection }

        /// iOS says whether it opened the app.
        func answer(_ opened: Bool) { answers.first?(opened) }

        /// The end of the transcription that has been running longest.
        func hear(_ words: String?) {
            guard !transcripts.isEmpty else { return }
            transcripts.removeFirst()(words)
        }

        /// Another app opens, and its question takes the screen.
        func replace(taking step: QuickReflectionView.PreviewStep?) throws {
            let next = Target(displayName: "YouTube", urlScheme: "youtube://")
            ctx.insert(next)
            try ctx.save()
            question = Question(target: next, surface: .appIntent, step: step)
        }
    }

    private struct Screen: View {
        @ObservedObject var standing: Standing
        let textSize: DynamicTypeSize

        var body: some View {
            let question = standing.question
            QuickReflectionView(
                target: question.target, startedAt: Date(), surface: question.surface.rawValue,
                reflectionMode: question.surface == .closeIntent ? .afterClosing : .beforeOpening,
                adoptedReachId: question.adopted?.id,
                // "I'm reaching for it" brings a reach along too.
                fromNotification: question.adopted != nil && question.surface == .appIntent,
                launch: { _, answer in standing.answers.append(answer) },
                startRecording: { await standing.openMicrophone() },
                transcribe: { _ in
                    await withCheckedContinuation { said in
                        standing.transcripts.append { said.resume(returning: $0) }
                    }
                },
                holdOpen: {
                    standing.held += 1
                    standing.holds += 1
                    return { standing.held -= 1 }
                },
                clock: { Date(timeIntervalSinceNow: standing.hoursLater * 3600) },
                previewStep: question.step
            ) { standing.closes += 1 }
                .id(question.id)   // what the cover does when its item changes
                .onGeometryChange(for: CGSize.self) { $0.size } action: { standing.took = $0 }
                .frame(width: standing.room?.width, height: standing.room?.height)
                .environment(\.scenePhase, standing.phase)
                .environment(\.modelContext, standing.ctx)
                .environment(\.dynamicTypeSize, textSize)
        }
    }

    private var standing: Standing?

    override func tearDown() {
        takeDown()
        RetriggerGuard.stampAny(at: .distantPast)
        FailureLog.shared.clear()   // some of these refuse to open the app
        super.tearDown()
    }

    /// One question at a time, as in the app.
    private func takeDown() {
        guard let it = standing else { return }
        it.transcripts.forEach { $0(nil) }
        it.window?.isHidden = true
        it.window?.rootViewController = nil
        for target in (try? it.ctx.fetch(FetchDescriptor<Target>())) ?? [] {
            RetriggerGuard.forget(target.id)
        }
        standing = nil
    }

    private func stand(_ surface: Surface = .appIntent,
                       app: String = "Reddit", scheme: String = "reddit://",
                       on adopted: Reach? = nil,
                       taking step: QuickReflectionView.PreviewStep? = nil,
                       in phase: ScenePhase = .active,
                       microphone: @escaping Microphone = Standing.opensAtOnce,
                       room: CGSize? = nil, textSize: DynamicTypeSize = .large) async throws -> Standing {
        takeDown()
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let target = Target(displayName: app, urlScheme: scheme)
        let it = Standing(phase: phase, ctx: ModelContext(container),
                          question: Question(target: target, surface: surface,
                                             adopted: adopted, step: step))
        it.openMicrophone = microphone
        it.room = room
        it.ctx.insert(target)
        if let adopted {
            it.ctx.insert(adopted)
            adopted.target = target
        }
        try it.ctx.save()
        standing = it

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: Screen(standing: it, textSize: textSize))
        window.makeKeyAndVisible()
        it.window = window
        await wait("the reach is logged as the screen shows") { it.reaches.count == 1 }
        return it
    }

    private func wait(_ what: String, upTo seconds: Int = 5, until done: () -> Bool) async {
        for _ in 0..<seconds * 20 where !done() { try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done(), what)
    }

    /// Long enough for something that must not happen to have happened.
    private func settle() async { try? await Task.sleep(for: .milliseconds(400)) }

    /// What the field then says, as if it had been typed.
    private func write(_ words: String, in screen: UIView?) async throws {
        let field = try XCTUnwrap(screen?.firstTextView)
        field.text = words
        field.delegate?.textViewDidChange?(field)
        await settle()
    }

    // MARK: - Untouched

    func testLeavingAnUntouchedQuestionClosesItAndKeepsTheReach() async throws {
        // For a mirror of their own, leaving is the only way to what they reached for.
        for surface in [Surface.appIntent, .byHand] {
            let it = try await stand(surface, scheme: surface == .byHand ? "" : "reddit://")

            it.phase = .inactive
            await settle()
            XCTAssertEqual(it.closes, 0, "Control Center and a permission alert are not leaving")
            XCTAssertFalse(RetriggerGuard.shouldReflect(it.target.id),
                           "but from here on the app may be open before the background comes")
            RetriggerGuard.stamp(it.target.id, at: .distantPast)

            it.phase = .background
            await wait("leaving closes it") { it.closes == 1 }
            XCTAssertEqual(MirrorStats.reaches(it.reaches).count, 1, "the reach stays")
            XCTAssertNil(it.words)
            XCTAssertFalse(RetriggerGuard.shouldReflect(it.target.id),
                           "going into the app moments later is this same reach")

            it.phase = .active
            await settle()
            it.phase = .background
            await settle()
            XCTAssertEqual(it.closes, 1, "closing twice is harmless")
        }
    }

    /// Writing about nothing they are opening, and after closing: no reach is
    /// under way that the window could belong to.
    func testLeavingAnythingElseArmsNothing() async throws {
        for surface in [Surface.manual, .closeIntent] {
            let it = try await stand(surface)
            for phase in [ScenePhase.inactive, .background] {
                await settle()
                it.phase = phase
            }
            await wait("leaving closes it") { it.closes == 1 }
            XCTAssertTrue(RetriggerGuard.shouldReflect(it.target.id), surface.rawValue)
        }
    }

    func testAKeyboardWithNothingTypedIsStillUntouched() async throws {
        let it = try await stand(taking: .tapEmptySpace)
        await settle()
        it.phase = .background
        await wait("leaving closes it") { it.closes == 1 }
    }

    /// The question arrives while the scene is still coming forward.
    func testAQuestionWaitsUntilItHasBeenSeen() async throws {
        let it = try await stand(in: .background)
        it.phase = .inactive
        await settle()
        XCTAssertNil(RetriggerGuard.lastStamp(it.target.id), "they are coming, not going")
        it.phase = .background
        await settle()
        XCTAssertEqual(it.closes, 0, "nobody has seen it yet")

        it.phase = .active
        await settle()
        it.phase = .background
        await wait("seen, and then left") { it.closes == 1 }
    }

    // MARK: - With something in it

    /// The screen waits, and the words no longer depend on the app surviving
    /// until they come back.
    func testLeavingWithWordsKeepsTheScreenAndWritesThemDown() async throws {
        let it = try await stand(taking: .type)
        await settle()
        it.phase = .background
        await wait("the words are on the reach") { it.words == "bored, waiting for the kettle" }
        await settle()
        XCTAssertEqual(it.closes, 0, "the screen is still there to come back to")
        XCTAssertEqual(it.reaches.first?.inputMethod, InputMethod.typed.rawValue)
        XCTAssertFalse(RetriggerGuard.shouldReflect(it.target.id),
                       "going into the app now is this same reach, however long they wrote")
    }

    /// It waits as long as they like, but the reach does not. Hours later they
    /// find it in Impulse Mirror, leave it standing once more and open the app:
    /// that is a new reach, and it must be asked about and counted.
    func testAQuestionFromThisMorningArmsNothingTonight() async throws {
        for (hours, isTheSame) in [(0.1, true), (9, false)] {
            let it = try await stand(taking: .type)
            await settle()
            it.phase = .background
            await wait("written down") { it.words != nil }
            RetriggerGuard.stamp(it.target.id, at: .distantPast)

            it.hoursLater = hours
            for phase in [ScenePhase.inactive, .active, .inactive, .background] {
                it.phase = phase
                await settle()
            }
            XCTAssertNotEqual(RetriggerGuard.shouldReflect(it.target.id), isTheSame, "\(hours) hours")

            // Closing it then is no different from leaving it.
            guard !isTheSame else { continue }
            it.phase = .active
            it.question.step = .save
            await settle()
            it.phase = .background
            await wait("it closes") { it.closes == 1 }
            XCTAssertTrue(RetriggerGuard.shouldReflect(it.target.id))
        }
    }

    /// The same for a notification that lay there until they answered it.
    /// Eighteen minutes in they are still in the app, and go back to it.
    func testAnsweringAnOldNotificationArmsNothing() async throws {
        for (hours, isTheSame) in [(0.1, true), (0.3, true), (9, false)] {
            let reach = asked()
            reach.at = Date(timeIntervalSinceNow: -hours * 3600)
            let it = try await stand(on: reach, taking: .answer)
            await settle()
            it.phase = .background
            await wait("the answer is on the reach") { it.words != nil }
            XCTAssertNotEqual(RetriggerGuard.shouldReflect(it.target.id), isTheSame, "\(hours) hours")

            // And coming straight back to it does not make it new again.
            guard !isTheSame else { continue }
            for phase in [ScenePhase.inactive, .active, .inactive, .background] {
                it.phase = phase
                await settle()
            }
            XCTAssertTrue(RetriggerGuard.shouldReflect(it.target.id))
        }
    }

    func testLeavingTheConfirmationClosesItAndKeepsTheWords() async throws {
        let it = try await stand(taking: .save)
        await settle()
        it.phase = .background
        await wait("leaving closes it") { it.closes == 1 }
        XCTAssertEqual(it.words, "bored, waiting for the kettle")
        XCTAssertEqual(it.reaches.count, 1)
    }

    // MARK: - Arriving from the notification (0094)

    /// The reach a question went out for. It may say something by now.
    private func asked(saying words: String? = nil, _ method: InputMethod? = nil) -> Reach {
        Reach(at: Date(), surface: Surface.appIntent.rawValue, intercepted: true,
              reflection: words, inputMethod: method?.rawValue)
    }

    /// Not the page and then the drawer: what is there at once is what stays.
    func testTheDrawerIsUpFromTheFirstFrame() async throws {
        let it = try await stand(on: asked())
        let first = try picture(it)
        await settle()
        XCTAssertEqual(try picture(it).pixels, first.pixels, "nothing changes under their eyes")

        let page = try await stand()
        await settle()
        XCTAssertNotEqual(try picture(page).pixels, first.pixels, "and it is not the page")
    }

    /// At the largest type the page behind the drawer is taller than a small
    /// phone, and it took Back off the top of the screen with it.
    func testTheScreenIsNoTallerThanThePhone() async throws {
        let room = CGSize(width: 320, height: 548)
        let it = try await stand(on: asked(), room: room, textSize: .accessibility5)
        await settle()
        XCTAssertEqual(it.took, room)
    }

    /// They gave one answer and went back to the app.
    func testLeavingAfterOneAnswerKeepsIt() async throws {
        let it = try await stand(on: asked(), taking: .answer)
        await settle()
        it.phase = .background
        await wait("the answer is on the reach") { it.words == "Right now I am looking something up." }
        await settle()
        XCTAssertEqual(it.closes, 0, "the next question is there to come back to")
        XCTAssertEqual(it.reaches.first?.inputMethod, InputMethod.buttons.rawValue)
        XCTAssertEqual(it.reaches.count, 1, "one open, one reach")
        XCTAssertFalse(RetriggerGuard.shouldReflect(it.target.id), "and still one when they are back")

        // Taken back, with a question still to come back to.
        it.phase = .active
        await settle()
        try await write("", in: it.window)
        it.phase = .background
        await wait("the answer is off it again") { it.words == nil }
        XCTAssertEqual(it.closes, 0)
    }

    /// Every other way in shows the page. "I'm reaching for it" does so with a
    /// reach to write on, too.
    func testNothingElseOpensTheDrawer() async throws {
        for surface in [Surface.appIntent, .deepLink, .manual, .byHand, .closeIntent] {
            let it = try await stand(surface, on: surface == .byHand ? asked() : nil, taking: .answer)
            await settle()
            it.phase = .background
            await wait("untouched, so leaving closes it") { it.closes == 1 }
            XCTAssertNil(it.words, surface.rawValue)
        }
    }

    /// The button asks what this screen came to ask, also after Back closed it,
    /// and somebody's own mirror in the words for something that is no app.
    func testTheButtonAsksTheRightQuestions() async throws {
        for (name, scheme, reach, answer) in [
            ("Reddit", "reddit://", nil, "I opened Reddit on purpose."),
            ("GTA", "", nil, "I reached for GTA on purpose."),
            ("Reddit", "reddit://", asked(), "Right now I am looking something up."),
        ] as [(String, String, Reach?, String)] {
            let it = try await stand(app: name, scheme: scheme, on: reach, taking: .quickReflect)
            await settle()
            it.phase = .background
            await wait(answer) { it.words == answer }
        }
    }

    /// How it was entered is about the words that are there, not about every
    /// button that was tapped on the way to them.
    func testOnlyTheWordsThatAreLeftSayHowTheyWereEntered() async throws {
        let picked = "Right now I am looking something up."
        for (step, field, method) in [
            (.somethingElse, ["for work"], .typed),   // it stands for no words
            (.answer, ["", "for work"], .typed),
            (.answer, [picked + " For work."], .mixed),
        ] as [(QuickReflectionView.PreviewStep, [String], InputMethod)] {
            let it = try await stand(on: asked(), taking: step)
            await settle()
            for words in field { try await write(words, in: it.window) }
            it.phase = .background
            await wait("written down") { it.words == field.last }
            XCTAssertEqual(it.reaches.first?.inputMethod, method.rawValue, "\(field)")
        }
    }

    /// Nothing done here costs them words the reach already had. They stay in
    /// front, and however often this is written down, they are there once.
    func testWordsTheReachHadStay() async throws {
        let had = "It was a long day."
        for (step, before, words, after) in [
            (nil, .spoken, had, .spoken),
            (.type, .typed, had + " bored, waiting for the kettle", .typed),
            (.type, .spoken, had + " bored, waiting for the kettle", .mixed),
            (.answer, .typed, had + " Right now I am looking something up.", .mixed),
            (.save, .typed, had + " bored, waiting for the kettle", .typed),
        ] as [(QuickReflectionView.PreviewStep?, InputMethod, String, InputMethod)] {
            let it = try await stand(on: asked(saying: had, before), taking: step)
            for phase in [ScenePhase.background, .active, .background] {
                await settle()
                it.phase = phase
            }
            await settle()
            XCTAssertEqual(it.words, words)
            XCTAssertEqual(it.reaches.first?.inputMethod, after.rawValue, words)
            XCTAssertEqual(it.reaches.count, 1)
        }
    }

    /// What was written here can be deleted here, as ever. Only that.
    func testDeletingTheNewWordsLeavesTheOldOnes() async throws {
        let it = try await stand(on: asked(saying: "It was a long day.", .spoken), taking: .type)
        await settle()
        it.phase = .background
        await wait("written down") { it.words == "It was a long day. bored, waiting for the kettle" }

        it.phase = .active
        await settle()
        let field = try XCTUnwrap(it.window?.firstTextView)
        field.selectAll(nil)
        field.deleteBackward()
        await settle()
        it.phase = .background
        await wait("and taken back") { it.words == "It was a long day." }
        XCTAssertEqual(it.reaches.first?.inputMethod, InputMethod.spoken.rawValue)
    }

    /// The next notification can be tapped while an answer to the last one still
    /// stands. Each has its own reach, or the same one if they tapped it twice.
    /// Through the app's own cover, since that is what mixed them up.
    func testTheNextNotificationStartsAfresh() async throws {
        let ctx = AppDatabase.shared.context
        let targets = ["Chess", "Checkers"].map { Target(displayName: $0, urlScheme: "") }
        let reaches = [asked(), asked()]
        for (target, reach) in zip(targets, reaches) {
            ctx.insert(target)
            ctx.insert(reach)
            reach.target = target
        }
        try ctx.save()

        func cover() -> UIViewController? {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).lazy.compactMap(\.rootViewController?.presentedViewController).first
        }
        func tap(_ index: Int, andWrite words: String) async throws {
            ReflectionRouter.shared.begin(targetId: targets[index].id, reachId: reaches[index].id,
                                          fromNotification: true)
            await wait("an empty field, before \(words)") { cover()?.view.firstTextView?.text == "" }
            try await write(words, in: cover()?.view)
        }

        try await tap(0, andWrite: "One.")
        try await tap(0, andWrite: "Two.")
        try await tap(1, andWrite: "Three.")
        ReflectionRouter.shared.clear()
        await wait("the screen is gone") { cover() == nil }

        XCTAssertEqual(reaches.map(\.reflection), ["One. Two.", "Three."])
        reaches.forEach(ctx.delete)
        targets.forEach(ctx.delete)
        try ctx.save()
    }

    // MARK: - With a recording running

    /// Leaving ends it, and whether that closes the screen waits until it is
    /// known what was said.
    func testLeavingARecordingWaitsForItsWords() async throws {
        for said in ["waiting for the kettle", nil] {
            let it = try await stand(taking: .record)
            await wait("it is recording") { JournalRecorder.shared.isRecording }
            it.phase = .background
            await wait("it is being transcribed") { it.transcripts.count == 1 }
            await settle()
            XCTAssertFalse(JournalRecorder.shared.isRecording, "the microphone does not go with them")
            XCTAssertEqual(it.closes, 0, "there may be words in it")
            XCTAssertEqual(it.held, 1, "iOS would stop the app before they are written down")
            XCTAssertFalse(RetriggerGuard.shouldReflect(it.target.id), "leaving armed the window")
            RetriggerGuard.stamp(it.target.id, at: .distantPast)

            it.hear(said)
            guard said != nil else {
                await wait("nothing was said, so it closes after all") { it.closes == 1 }
                await wait("iOS may stop the app again") { it.held == 0 }
                XCTAssertNil(it.words)
                XCTAssertTrue(RetriggerGuard.shouldReflect(it.target.id), "and only leaving does")
                continue
            }
            await wait("the words are on the reach") { it.words == said }
            await wait("and iOS may stop the app again") { it.held == 0 }
            await settle()
            XCTAssertEqual(it.holds, 1, "asked for once")
            XCTAssertTrue(RetriggerGuard.shouldReflect(it.target.id),
                          "the app may be opening by now, and that is a reach of its own")
            XCTAssertEqual(it.closes, 0, "the screen is still there to come back to")
            XCTAssertEqual(it.reaches.first?.inputMethod, InputMethod.spoken.rawValue)
        }
    }

    /// They need not wait for the words either. The way on that turns up when
    /// they are slow leads on, and the words still find their reach.
    func testASlowTranscriptionHoldsNobodyUp() async throws {
        for opens in [true, false] {
            let it = try await stand(taking: .record)
            await wait("it is recording") { JournalRecorder.shared.isRecording }
            it.phase = .background
            await wait("it is being transcribed") { it.transcripts.count == 1 }
            it.phase = .active
            // Nothing stands there at first, so press until something does.
            await wait("the app is asked for", upTo: 10) {
                it.question.step = it.question.step == .skip ? nil : .skip
                return it.answers.count == 1
            }
            it.answer(opens)
            await settle()
            if opens {
                it.phase = .background
                await wait("the app is open, so it closes") { it.closes == 1 }
            }
            it.hear("waiting for the kettle")
            await wait("the words are on the reach") { it.words == "waiting for the kettle" }
            await settle()
            XCTAssertEqual(it.closes, opens ? 1 : 0, "a failed open still has its note to show")
            XCTAssertEqual(it.reaches.first?.inputMethod, InputMethod.spoken.rawValue)
        }
    }

    /// The journal keeps the reach when deleting its words. A transcript from
    /// the old question must not put them back, even over a fresh answer.
    func testDeletingAnEntryDiscardsItsUnfinishedTranscript() async throws {
        for replacement in [nil, "New answer"] as [String?] {
            let it = try await stand(taking: .type)
            await settle()
            it.question.step = .record
            await wait("it is recording") { JournalRecorder.shared.isRecording }
            it.phase = .background
            await wait("the draft is saved and speech is pending") {
                it.words != nil && it.transcripts.count == 1
            }
            let entry = try XCTUnwrap(it.reaches.first)
            try it.replace(taking: nil)
            it.phase = .active
            await wait("the first screen is gone") { it.reaches.count == 2 }

            JournalWords.clear(entry)
            try it.ctx.save()
            if let replacement {
                entry.reflection = replacement
                entry.inputMethod = InputMethod.typed.rawValue
                try it.ctx.save()
            }
            it.hear("Late transcript")
            await wait("even discarded work gives its time back") { it.held == 0 }
            XCTAssertEqual(entry.reflection, replacement)
            XCTAssertEqual(entry.inputMethod, replacement == nil ? nil : InputMethod.typed.rawValue)
            XCTAssertEqual(it.reaches.count, 2)
        }
    }

    // MARK: - When another question takes the screen

    /// They swipe up in the middle of a recording and open another app before
    /// it is transcribed. The first question is over then, and must not close
    /// the second or stop its recording. What was said into the first still
    /// belongs to its own reach.
    func testAReplacedQuestionLeavesTheNextOneAlone() async throws {
        for said in ["waiting for the kettle", nil] {
            let it = try await stand(taking: .record)
            let first = it.target
            await wait("it is recording") { JournalRecorder.shared.isRecording }
            it.phase = .background
            await wait("it is being transcribed") { it.transcripts.count == 1 }

            try it.replace(taking: .record)
            it.phase = .active
            await wait("the next one is recording") { JournalRecorder.shared.isRecording }
            it.hear(said)
            await settle()
            XCTAssertEqual(it.closes, 0, "the next question still stands")
            XCTAssertTrue(JournalRecorder.shared.isRecording, "and still listens")
            XCTAssertEqual(first.reaches.map(\.reflection), [said])
            XCTAssertEqual(it.target.reaches.map(\.reflection), [nil])
        }
    }

    /// The next question can be about the same reach, when its notification is
    /// tapped twice. Left empty, it must not wipe what the first one still
    /// brings.
    func testLateWordsStayWhenTheNextQuestionIsAboutTheSameReach() async throws {
        let it = try await stand(on: asked(), taking: .record)
        await wait("it is recording") { JournalRecorder.shared.isRecording }
        it.phase = .background
        await wait("it is being transcribed") { it.transcripts.count == 1 }
        it.question = Question(target: it.target, surface: .appIntent, adopted: it.question.adopted)
        it.phase = .active
        await settle()
        it.hear("Too tired to cook.")
        await wait("nobody is left to save them") { it.words == "Too tired to cook." }
        XCTAssertEqual(it.reaches.first?.inputMethod, InputMethod.spoken.rawValue)

        it.phase = .background
        await wait("untouched, so leaving closes it") { it.closes == 1 }
        XCTAssertEqual(it.words, "Too tired to cook.")
    }

    /// The same, with the first microphone still opening. That recording never
    /// begins, and the one that is running is not its own to stop.
    func testAMicrophoneThatNeverOpenedStopsNothing() async throws {
        var opened: ((String?) -> Void)?
        let it = try await stand(taking: .record, microphone: {
            await withCheckedContinuation { said in opened = { said.resume(returning: $0) } }
        })
        await wait("the microphone is opening") { opened != nil }
        it.phase = .background
        await settle()

        it.openMicrophone = Standing.opensAtOnce
        try it.replace(taking: .record)
        it.phase = .active
        await wait("the next one is recording") { JournalRecorder.shared.isRecording }
        opened?(nil)   // the recorder's answer to a start that was overtaken
        await settle()
        XCTAssertEqual(it.closes, 0, "the next question still stands")
        XCTAssertTrue(JournalRecorder.shared.isRecording, "and still listens")
    }

    func testALateAnswerFromIOSLeavesTheNextQuestionAlone() async throws {
        let it = try await stand(taking: .skip)
        await wait("iOS is asked") { it.answers.count == 1 }
        it.phase = .background
        await settle()
        try it.replace(taking: nil)
        it.phase = .active
        await settle()
        it.answer(true)
        await settle()
        XCTAssertEqual(it.closes, 0)
    }

    /// Being taken off the screen is how a question learns it was replaced. If
    /// the same one is ever put back, its buttons are still the only way out.
    func testAQuestionThatComesBackCanStillBeClosed() async throws {
        let it = try await stand()
        let host = it.window?.rootViewController
        it.window?.rootViewController = UIViewController()
        await settle()
        it.window?.rootViewController = host
        await settle()
        it.phase = .background
        await wait("leaving closes it") { it.closes == 1 }
    }

    // MARK: - Opening the app

    /// It stands until the app has come forward, and goes with the switch. That
    /// must not wait on having been seen: whoever pressed the button saw it.
    func testOpeningTheAppClosesTheQuestionOnTheWayOut() async throws {
        for phase in [ScenePhase.active, .inactive] {
            let it = try await stand(taking: .skip, in: phase)
            await wait("iOS is asked") { it.answers.count == 1 }
            it.answer(true)
            await settle()
            XCTAssertEqual(it.closes, 0, "any sooner and it slides away under the switch")

            it.phase = .background
            await wait("gone with the switch, not seconds later", upTo: 1) { it.closes == 1 }
            XCTAssertFalse(RetriggerGuard.shouldReflect(it.target.id),
                           "the open it causes is this same reach")
        }
    }

    /// The background can come before iOS's answer does, and the answer can be
    /// no. Then there is a note to come back to.
    func testLeavingWhileTheAppIsOpeningWaitsForTheAnswer() async throws {
        for opened in [true, false] {
            let it = try await stand(taking: .open)
            await wait("iOS is asked") { it.answers.count == 1 }
            it.phase = .background
            await settle()
            XCTAssertEqual(it.closes, 0, "nobody knows yet how it went")

            it.answer(opened)
            await settle()
            XCTAssertEqual(it.closes, opened ? 1 : 0)
            XCTAssertEqual(it.words, "bored, waiting for the kettle")
            guard !opened else { continue }

            it.phase = .active
            await settle()
            XCTAssertEqual(it.closes, 0, "the note is there to read")
            it.phase = .background
            await wait("read, and left") { it.closes == 1 }
        }
    }

    /// The switch never came. The button is spent, so the question may not
    /// wait for it for good.
    func testAnOpenThatLeadsNowhereStillCloses() async throws {
        let it = try await stand(taking: .skip)
        await wait("iOS is asked") { it.answers.count == 1 }
        it.answer(true)
        await wait("a few seconds, and it goes by itself") { it.closes == 1 }
    }

    /// By the time iOS answered the second one we would be in the background,
    /// and the answer would be no, about an app that did open.
    func testADoubleTapAsksForTheAppOnce() async throws {
        let it = try await stand(taking: .doubleSkip)
        await wait("iOS is asked") { !it.answers.isEmpty }
        await settle()
        XCTAssertEqual(it.answers.count, 1)
    }

    // MARK: - What iOS photographs

    /// iOS photographs the app on its way out and shows that picture on the
    /// way back in. A question that leaving closed must not be in it, and one
    /// that is still waiting should be.
    func testAClosedQuestionLeavesABlankPicture() async throws {
        for (step, isBlank) in [(nil, true), (.save, true), (.type, false)]
            as [(QuickReflectionView.PreviewStep?, Bool)] {
            let it = try await stand(taking: step)
            await settle()
            XCTAssertFalse(try looksBlank(it), "it is on screen")
            // And not on the way back in either, however long the cover takes.
            for phase in [ScenePhase.background, .inactive, .active] {
                it.phase = phase
                await settle()
                XCTAssertEqual(try looksBlank(it), isBlank,
                               "\(step?.rawValue ?? "untouched"), \(phase)")
            }
        }
    }

    /// One colour from edge to edge.
    private func looksBlank(_ it: Standing) throws -> Bool {
        let (cg, bytes) = try picture(it)
        // At half its size a screen 375 points wide ends in the middle of a
        // pixel, so the last row and column are part paper and part nothing.
        return (0..<cg.height - 1).allSatisfy { row in
            (0..<cg.width - 1).allSatisfy { column in
                let at = row * cg.bytesPerRow + column * 4
                return bytes[at..<at + 4].elementsEqual(bytes.prefix(4))
            }
        }
    }

    private func picture(_ it: Standing) throws -> (image: CGImage, pixels: Data) {
        let window = try XCTUnwrap(it.window)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 0.5
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let cg = try XCTUnwrap(image.cgImage)
        return (cg, try XCTUnwrap(cg.dataProvider?.data as Data?))
    }

    // MARK: - Small phones, large text

    /// The screen is one column with its buttons at the bottom, so all of them
    /// are on it exactly when the column takes no more room than there is.
    func testTheLastButtonStaysOnTheScreenAtTheLargestText() async throws {
        // The room between the safe areas, and what a keyboard leaves of it.
        // Zoomed, the SE has too little left: part of Save is covered there.
        let phones: [(name: String, room: CGSize, typing: CGFloat?)] = [
            ("an iPhone SE", CGSize(width: 375, height: 647), 387),
            ("a 6.1 inch iPhone, zoomed", CGSize(width: 320, height: 617), 354),
            ("an iPhone SE, zoomed", CGSize(width: 320, height: 548), nil),
        ]
        for phone in phones {
            for step in [nil, .type, .transcribe, .open] as [QuickReflectionView.PreviewStep?] {
                var room = phone.room
                if step == .type {
                    guard let left = phone.typing else { continue }
                    room.height = left
                }
                let it = try await stand(app: "MyFitnessPal", taking: step,
                                         room: room, textSize: .accessibility5)
                if step == .open {
                    await wait("iOS is asked") { it.answers.count == 1 }
                    it.answer(false)
                }
                await settle()
                XCTAssertGreaterThan(it.took.height, 0)
                XCTAssertLessThanOrEqual(it.took.height, room.height,
                                         "\(phone.name), \(step?.rawValue ?? "untouched")")
            }
        }
    }

    // MARK: - No reach to shield

    /// Writing from the mirror, and a question about a session that is over,
    /// must not arm the cooldown: it would swallow the next real open.
    func testOnlyAReachArmsTheCooldown() async throws {
        for surface in [Surface.manual, .closeIntent] {
            let it = try await stand(surface)
            it.phase = .inactive
            await settle()
            it.phase = .background
            await wait("leaving closes it") { it.closes == 1 }
            XCTAssertNil(RetriggerGuard.lastStamp(it.target.id), surface.rawValue)

            let written = try await stand(surface, taking: .type)
            await settle()
            written.phase = .background
            await wait("the words are kept") { written.words != nil }
            await settle()
            XCTAssertNil(RetriggerGuard.lastStamp(written.target.id), surface.rawValue)
        }
    }

    /// The Mac's panel is closed from outside the question, and has to do what
    /// the question's own exits do.
    func testClosingTheMacPanelArmsTheCooldownForAReach() {
        for (surface, arms) in [(Surface.macAppOpen, true), (.manual, false), (.closeIntent, false)] {
            let id = UUID()
            defer { RetriggerGuard.forget(id) }
            ReflectionRouter.shared.pending = PendingReflection(
                kind: .app(id), startedAt: Date(), surface: surface.rawValue)
            ReflectionRouter.shared.closeFromPanel()
            XCTAssertNil(ReflectionRouter.shared.pending)
            XCTAssertEqual(RetriggerGuard.lastStamp(id) != nil, arms, surface.rawValue)
        }
    }
}

private extension UIView {
    var firstTextView: UITextView? {
        self as? UITextView ?? subviews.lazy.compactMap(\.firstTextView).first
    }
}
#endif

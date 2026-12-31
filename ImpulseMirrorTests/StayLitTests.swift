import XCTest
@testable import ImpulseMirror

/// The phone does not lock itself on somebody who is still thinking (0094).
@MainActor
final class StayLitTests: XCTestCase {
    private var isLit: Bool { UIApplication.shared.isIdleTimerDisabled }

    override func tearDown() {
        UIApplication.shared.isIdleTimerDisabled = false
        super.tearDown()
    }

    private func wait(_ what: String, until done: () -> Bool) async {
        for _ in 0..<100 where !done() { try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done(), what)
    }

    func testAQuestionStaysLitOnlyWhileItIsNew() async {
        let question = Task { await StayLit.whileNew(for: .milliseconds(400)) { true } }
        await wait("lit as it comes up") { isLit }
        await question.value
        XCTAssertFalse(isLit, "then the phone may lock as ever")
    }

    func testItGoesWithTheQuestion() async {
        var isUp = true
        let question = Task { await StayLit.whileNew { isUp } }
        await wait("lit as it comes up") { isLit }
        isUp = false
        question.cancel()
        await question.value
        XCTAssertFalse(isLit)

        await StayLit.whileNew { false }
        XCTAssertFalse(isLit, "nothing is up")
    }

    /// The first one ends when the second has already come up, and must not take
    /// the light from it.
    func testTheNextQuestionIsLitAsWell() async {
        let first = Task { await StayLit.whileNew { true } }
        await wait("lit as it comes up") { isLit }
        first.cancel()
        await first.value
        XCTAssertTrue(isLit)
    }

    /// Nothing understood, and they go on thinking: the recording that ended
    /// switches off its own light, not the question's.
    func testARecordingThatEndsLeavesANewQuestionLit() async {
        var isUp = true
        let question = Task { await StayLit.whileNew { isUp } }
        await wait("lit as it comes up") { isLit }
        _ = JournalRecorder.shared.stop()
        XCTAssertTrue(isLit, "the question is as new as before")
        isUp = false
        question.cancel()
        await question.value
        UIApplication.shared.isIdleTimerDisabled = true
        _ = JournalRecorder.shared.stop()
        XCTAssertFalse(isLit, "with no question a recording ends dark, as ever")
    }

    /// The app does it for every question, and stops.
    func testTheAppDoesIt() async {
        ReflectionRouter.shared.beginIncompleteSetup()
        await wait("lit as it comes up") { isLit }
        ReflectionRouter.shared.clear()
        await wait("and back to normal when it is gone") { !isLit }
    }
}

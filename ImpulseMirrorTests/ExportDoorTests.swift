import SwiftData
import SwiftUI
import XCTest
@testable import ImpulseMirror

/// The way to the export drawer, which Settings and the Overview share (0094).
/// What the file holds is `ReflectionsExportTests`'.
@MainActor
final class ExportDoorTests: XCTestCase {
    private var ctx: ModelContext!

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]))
        let reddit = Target(displayName: "Reddit", urlScheme: "reddit://")
        ctx.insert(reddit)
        ctx.insert(Reach(target: reddit, at: .now, surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "bored"))
        ReflectionsExport.cleanup()
    }

    override func tearDown() {
        ReflectionsExport.cleanup()
        ctx = nil
        super.tearDown()
    }

    /// Where the log is written. The name is `ReflectionsExport`'s.
    private var isWritten: Bool {
        FileManager.default.fileExists(atPath: FileManager.default.temporaryDirectory
            .appendingPathComponent("impulse-mirror-export.json").path)
    }

    /// Until it has nothing left to do.
    private func tap(_ door: ExportDoor, times: Int = 1) async throws {
        for _ in 0..<times { door.open(ctx) }
        XCTAssertTrue(door.isWriting, "latched before anything else happens")
        for _ in 0..<500 where door.isWriting { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(door.isWriting)
    }

    /// Latch, app lock, write, drawer.
    func testNothingIsWrittenBeforeTheLockSaysYes() async throws {
        var writtenWhenAsked: Bool?
        let door = ExportDoor {
            writtenWhenAsked = self.isWritten
            return true
        }
        try await tap(door)
        XCTAssertEqual(writtenWhenAsked, false)
        XCTAssertTrue(isWritten)
        XCTAssertEqual(door.drawer?.written.rows, 1)
    }

    func testARefusedLockLeavesNothingBehind() async throws {
        let door = ExportDoor { false }
        try await tap(door)
        XCTAssertNil(door.drawer)
        XCTAssertFalse(isWritten)
    }

    /// Two taps in one turn asked for two faces, and wrote the log twice.
    func testASecondTapWhileItWorksDoesNothing() async throws {
        var asked = 0
        let door = ExportDoor { asked += 1; return true }
        try await tap(door, times: 2)
        XCTAssertEqual(asked, 1)
        door.close()
        try await tap(door)
        XCTAssertEqual(asked, 2, "and it opens again")
    }

    /// Every reflection in full is in that file, and it goes with the drawer.
    func testClosingTheDrawerDeletesTheFile() async throws {
        let door = ExportDoor { true }
        try await tap(door)
        XCTAssertTrue(isWritten)
        door.close()
        XCTAssertNil(door.drawer)
        XCTAssertFalse(isWritten)
    }

    /// A Mac can have two windows, and both write to the same place. Going back in
    /// one of them took the file away from the drawer in the other.
    func testADoorWithNothingOpenLeavesTheFileOfAnotherOneAlone() async throws {
        try await tap(ExportDoor { true })
        ExportDoor { true }.callOff()
        XCTAssertTrue(isWritten)
    }

    #if os(iOS)
    // MARK: - On a page

    @Observable
    final class Page { var isThere = true }

    struct PageView: View {
        let page: Page
        let door: ExportDoor
        var body: some View { if page.isThere { Color.clear.exportDrawer(door) } }
    }

    private func show(_ door: ExportDoor, on page: Page = Page()) throws -> TestScreen {
        let screen = try XCTUnwrap(TestScreen(PageView(page: page, door: door)))
        addTeardownBlock { @MainActor in
            screen.close()
            ReflectionRouter.shared.clear()
        }
        return screen
    }

    /// The app lock, asking until somebody answers.
    private func openWhileTheLockAsks(on page: Page = Page(), then happens: () -> Void,
                                      _ message: String) throws {
        var answer: CheckedContinuation<Bool, Never>?
        let door = ExportDoor { await withCheckedContinuation { answer = $0 } }
        let screen = try show(door, on: page)
        door.open(ctx)
        XCTAssertTrue(screen.eventually { answer != nil })
        happens()
        screen.spin(0.5)
        answer?.resume(returning: true)
        XCTAssertTrue(screen.eventually { !door.isWriting })
        XCTAssertNil(door.drawer, message)
        XCTAssertFalse(isWritten, message)
    }

    /// The X and a swipe tell nobody but the binding.
    func testADrawerSwipedAwayTakesTheFileWithIt() throws {
        let door = ExportDoor { true }
        let screen = try show(door)
        door.open(ctx)
        XCTAssertTrue(screen.eventually { screen.cover != nil })
        screen.spin(0.7)
        XCTAssertNotNil(door.drawer, "it does not count as leaving the page")
        XCTAssertTrue(isWritten)
        door.drawer = nil
        XCTAssertTrue(screen.eventually { !self.isWritten })
    }

    func testAQuestionFromOutsideTakesTheDrawerAway() throws {
        let door = ExportDoor { true }
        let screen = try show(door)
        door.open(ctx)
        XCTAssertTrue(screen.eventually { screen.cover != nil })
        screen.spin(0.7)
        ReflectionRouter.shared.begin(targetId: UUID())
        XCTAssertTrue(screen.eventually { door.drawer == nil && !self.isWritten })
    }

    /// Only closing it was not enough: nothing was open yet, and the right face
    /// then opened the drawer over the question, or over the home.
    func testAnExportStillOnItsWayIsCalledOff() throws {
        try openWhileTheLockAsks(then: { ReflectionRouter.shared.begin(targetId: UUID()) },
                                 "a question has come")
        ReflectionRouter.shared.clear()
        let page = Page()
        try openWhileTheLockAsks(on: page, then: { page.isThere = false }, "the page has gone")
    }
    #endif
}

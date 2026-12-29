#if os(iOS)
import SwiftData
import SwiftUI
import XCTest
@testable import ImpulseMirror

/// "See your mirror" leads to the mirror from wherever the question came up
/// (0094), also from a page that was open above the mirror. The stack's path
/// knows nothing of that page: asked for the same mirror once more, it left the
/// entries standing on top.
@MainActor
final class WayToMirrorTests: XCTestCase {

    private var screen: TestScreen?
    private var container: ModelContainer?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        MirrorRouter.shared.clear()
    }

    func testItClosesThePageAboveTheMirror() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        self.container = container
        let target = Target(displayName: "Chess", urlScheme: "chess://", sortOrder: 0)
        container.mainContext.insert(target)
        let reach = Reach(target: target, at: Date().addingTimeInterval(-3_600),
                          surface: Surface.appIntent.rawValue, intercepted: true)
        reach.reflection = "bored"
        container.mainContext.insert(reach)
        try container.mainContext.save()

        MirrorRouter.shared.clear()
        let screen = try XCTUnwrap(TestScreen(TargetsListView().modelContainer(container),
                                                insteadOfHome: true))
        self.screen = screen
        XCTAssertTrue(screen.eventually { screen.pages == 1 }, "home")

        MirrorRouter.shared.show(target.id)
        XCTAssertTrue(screen.eventually { screen.pages == 2 }, "home and the mirror")
        for time in ["the first time", "and from there again"] {
            screen.spin(0.7)   // pushed, and settled
            guard screen.eventually({ screen.press("See all entries for Chess") }) else {
                throw XCTSkip("nothing can be pressed from a test here")
            }
            XCTAssertTrue(screen.eventually { screen.pages == 3 }, "its entries above it, \(time)")
            screen.spin(0.7)
            MirrorRouter.shared.show(target.id)
            XCTAssertTrue(screen.eventually { screen.pages == 2 }, "the mirror and nothing above it, \(time)")
        }
    }
}
#endif

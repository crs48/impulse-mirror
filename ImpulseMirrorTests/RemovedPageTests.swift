import SwiftData
import SwiftUI
import XCTest
@testable import ImpulseMirror

/// A removed mirror's page closes, whichever of its two faces it shows (0094):
/// the setup guide while nothing has ever run, the report once something has.
/// Left standing, it offers to connect a mirror that no longer asks or counts.
@MainActor
final class RemovedPageTests: XCTestCase {

    private var window: UIWindow?
    /// Kept for as long as the test itself: a window that is on its way out can
    /// draw once more, and asks the mirror it shows for its name.
    private var container: ModelContainer?

    override func tearDown() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        super.tearDown()
    }

    func testThePageOfAMirrorThatWasNeverConnectedCloses() throws {
        try remove(aMirrorWith: 0)
    }

    func testThePageOfAMirrorWithReachesCloses() throws {
        try remove(aMirrorWith: 3)
    }

    private func remove(aMirrorWith reaches: Int, line: UInt = #line) throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        self.container = container
        let target = Target(displayName: "Chess", urlScheme: "chess://", sortOrder: 0)
        container.mainContext.insert(target)
        for hour in 0..<reaches {
            container.mainContext.insert(Reach(target: target, at: Date().addingTimeInterval(-3_600 * Double(hour + 1)),
                                               surface: Surface.appIntent.rawValue, intercepted: true))
        }
        try container.mainContext.save()
        XCTAssertEqual(AutomationVerification.setupPending(for: target), true, line: line)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        self.window = window
        let home = Home()
        window.rootViewController = UIHostingController(
            rootView: HomeView(home: home, target: target).modelContainer(container))
        window.isHidden = false

        XCTAssertTrue(eventually { home.hasShownThePage }, "the page never came up", line: line)
        spin(0.7)   // pushed, and settled
        XCTAssertEqual(home.path.count, 1, "it stays while there is a mirror", line: line)

        target.isTracked = false
        try container.mainContext.save()
        XCTAssertTrue(eventually { home.path.isEmpty }, "its mirror is gone and it still stands", line: line)
    }

    @Observable @MainActor
    final class Home {
        var path = NavigationPath([0])
        var hasShownThePage = false
    }

    private struct HomeView: View {
        @Bindable var home: Home
        let target: Target

        var body: some View {
            NavigationStack(path: $home.path) {
                Color.clear.navigationDestination(for: Int.self) { _ in
                    MirrorView(target: target).onAppear { home.hasShownThePage = true }
                }
            }
        }
    }

    private func eventually(_ holds: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(8)
        while !holds() {
            guard Date() < end else { return false }
            spin(0.05)
        }
        return true
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }
}

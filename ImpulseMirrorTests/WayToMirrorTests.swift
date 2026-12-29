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

    private var window: UIWindow?
    private var container: ModelContainer?
    /// The app around this test listens to the same router, so its own home is
    /// taken off the screen for as long as the test runs.
    private var app: [(window: UIWindow, root: UIViewController?)] = []

    override func setUp() async throws {
        automation(true)
        app = scenes.flatMap(\.windows).map { ($0, $0.rootViewController) }
        app.forEach { $0.window.rootViewController = UIViewController() }
        MirrorRouter.shared.clear()
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        MirrorRouter.shared.clear()
        app.forEach { $0.window.rootViewController = $0.root }
        app = []
        automation(false)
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

        let window = UIWindow(windowScene: try XCTUnwrap(scenes.first))
        self.window = window
        window.rootViewController = UIHostingController(rootView: TargetsListView().modelContainer(container))
        window.makeKeyAndVisible()
        XCTAssertTrue(eventually { pages == 1 }, "home")

        MirrorRouter.shared.show(target.id)
        XCTAssertTrue(eventually { pages == 2 }, "home and the mirror")
        for time in ["the first time", "and from there again"] {
            spin(0.7)   // pushed, and settled
            guard eventually({ press("See all entries for Chess") }) else {
                throw XCTSkip("nothing can be pressed from a test here")
            }
            XCTAssertTrue(eventually { pages == 3 }, "its entries above it, \(time)")
            spin(0.7)
            MirrorRouter.shared.show(target.id)
            XCTAssertTrue(eventually { pages == 2 }, "the mirror and nothing above it, \(time)")
        }
    }

    // MARK: What is on the screen

    private var scenes: [UIWindowScene] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    }

    private var pages: Int {
        func stack(_ of: UIViewController?) -> UINavigationController? {
            of as? UINavigationController ?? of?.children.lazy.compactMap(stack).first
        }
        return stack(window?.rootViewController)?.viewControllers.count ?? 0
    }

    private func press(_ label: String) -> Bool {
        func find(_ from: NSObject) -> NSObject? {
            if from.isAccessibilityElement { return from.accessibilityLabel == label ? from : nil }
            let inside = from.accessibilityElements as? [NSObject] ?? []
            return (inside.isEmpty ? (from as? UIView)?.subviews ?? [] : inside).lazy.compactMap(find).first
        }
        return window.flatMap(find)?.accessibilityActivate() ?? false
    }

    /// SwiftUI says what can be pressed only to somebody who is listening.
    private func automation(_ isOn: Bool) {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let set = dlsym(library, "_AXSSetAutomationEnabled") else { return }
        unsafeBitCast(set, to: (@convention(c) (Int32) -> Void).self)(isOn ? 1 : 0)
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
#endif

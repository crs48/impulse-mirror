import SwiftData
import SwiftUI
import XCTest
@testable import ImpulseMirror

/// The guide must still stand where somebody left it when they come back from
/// Shortcuts (0094).
///
/// iOS photographs an app in light and in dark each time it leaves the screen,
/// for the picture in the app switcher. On each of those turns SwiftUI can build
/// what a cover shows a second time, and Add a Mirror was back on its first step
/// whenever somebody went to Shortcuts to follow the steps.
///
/// Test classes run in the order of their names, and `AddScreenRenderTests`
/// times the first time this process shows that screen. Keep this one behind it.
@MainActor
final class GuideCoverTests: XCTestCase {

    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        super.tearDown()
    }

    func testTheGuideIsNotBuiltAgainWhenLightTurnsToDark() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let target = Target(displayName: "Chess", urlScheme: "chess://", sortOrder: 0)
        container.mainContext.insert(target)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        self.window = window
        let list = TrackedAppsView(setup: .init(target: target, asksStyle: false, showsUntrack: false))
        let stage = Stage()
        window.rootViewController = UIHostingController(
            rootView: Home(stage: stage) { list }.modelContainer(container))
        window.isHidden = false

        // The list opens its cover at once, and iOS 17 refuses that for good while the
        // sheet is not in the window yet. In the app it takes a tap on the sheet.
        XCTAssertTrue(eventually { self.isOnScreen(window.rootViewController?.presentedViewController) },
                      "the sheet never came up")
        stage.isReady = true
        XCTAssertTrue(eventually { self.guide != nil }, "the setup cover never came up")
        let guide = try XCTUnwrap(self.guide)

        for style in [UIUserInterfaceStyle.dark, .light, .dark, .light] {
            window.overrideUserInterfaceStyle = style
            XCTAssertTrue(eventually { self.guide?.traitCollection.userInterfaceStyle == style })
            spin(0.2)
        }
        XCTAssertTrue(self.guide === guide, "the guide was built again, and lost its place")
    }

    /// As the home screen presents Add a Mirror: a sheet that stands before a
    /// `navigationDestination`. Without that the cover is safe wherever it is,
    /// and this test could not fail. On iOS 17 it is always safe.
    private struct Home<AddMirror: View>: View {
        let stage: Stage
        @ViewBuilder let addMirror: () -> AddMirror
        @State private var path = NavigationPath()

        var body: some View {
            NavigationStack(path: $path) {
                Color.clear
                    .sheet(isPresented: .constant(true)) {
                        NavigationStack { if stage.isReady { addMirror() } }
                    }
                    .navigationDestination(for: UUID.self) { _ in EmptyView() }
            }
        }
    }

    /// Whether the sheet is up, so that the list may come.
    @Observable
    final class Stage { var isReady = false }

    private func isOnScreen(_ page: UIViewController?) -> Bool { page?.viewIfLoaded?.window != nil }

    /// The scroll view of the cover on screen. Another one means another guide.
    private var guide: UIScrollView? {
        guard let cover = window?.rootViewController?.presentedViewController?.presentedViewController,
              isOnScreen(cover) else { return nil }
        var views: [UIView] = [cover.view]
        while let view = views.popLast() {
            if let scroll = view as? UIScrollView { return scroll }
            views.append(contentsOf: view.subviews)
        }
        return nil
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func eventually(_ done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(20)
        while !done(), Date() < deadline { spin(0.05) }
        return done()
    }
}

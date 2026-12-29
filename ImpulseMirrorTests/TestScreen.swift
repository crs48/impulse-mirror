#if os(iOS)
import SwiftUI
import UIKit
@testable import ImpulseMirror

/// A view on the screen of the app that runs the tests (0094), for what can only
/// be seen, pressed or taken away there. It stands over that app's own home.
@MainActor
final class TestScreen {
    private let window: UIWindow
    private let homes: [(window: UIWindow, root: UIViewController)]

    /// Nil when the tests have no screen.
    /// - Parameter insteadOfHome: for a view that is a home itself. Both listen to
    ///   the same router, so the app's own is off the screen until `close`. No
    ///   question may come up meanwhile: SwiftUI cannot show it there then, and
    ///   shows none there ever after, which the next test finds out.
    init?(_ view: some View, insteadOfHome: Bool = false) {
        guard let scene = Self.scenes.first else { return nil }
        if insteadOfHome { Self.clearHome() }
        homes = !insteadOfHome ? [] : Self.scenes.flatMap(\.windows).compactMap { window in
            // Not the keyboard's, which only takes its own.
            guard let root = window.rootViewController, "\(type(of: root))".contains("HostingController")
            else { return nil }
            return (window, root)
        }
        homes.forEach { $0.window.rootViewController = UIViewController() }
        window = UIWindow(windowScene: scene)
        Self.listen(true)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
    }

    /// Takes down what a test has raised over the app's own home, which shows every
    /// question too, and waits until it is gone.
    static func clearHome() {
        ReflectionRouter.shared.clear()
        let end = Date().addingTimeInterval(8)
        repeat {   // it may still be on its way up
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        } while Date() < end && scenes.flatMap(\.windows).contains {
            $0.rootViewController?.presentedViewController != nil
        }
    }

    private static var scenes: [UIWindowScene] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
        homes.forEach { $0.window.rootViewController = $0.root }
        Self.listen(false)
    }

    /// What has come up over the view.
    var cover: UIViewController? { window.rootViewController?.presentedViewController }

    /// How many pages the stack holds, the first one included.
    var pages: Int {
        func stack(_ of: UIViewController?) -> UINavigationController? {
            of as? UINavigationController ?? of?.children.lazy.compactMap(stack).first
        }
        return stack(window.rootViewController)?.viewControllers.count ?? 0
    }

    /// Everything VoiceOver could read out, in its order.
    var texts: [String] { elements.compactMap(\.accessibilityLabel) }

    func press(_ label: String) -> Bool {
        elements.first { $0.accessibilityLabel == label }?.accessibilityActivate() ?? false
    }

    /// Every view of one kind, for what only its size can say.
    func views<Kind: UIView>(_ kind: Kind.Type) -> [Kind] {
        func all(_ view: UIView) -> [Kind] { (view as? Kind).map { [$0] } ?? view.subviews.flatMap(all) }
        return all(window)
    }

    private var elements: [NSObject] {
        func all(_ from: NSObject) -> [NSObject] {
            if from.isAccessibilityElement { return [from] }
            let inside = from.accessibilityElements as? [NSObject] ?? []
            return (inside.isEmpty ? (from as? UIView)?.subviews ?? [] : inside).flatMap(all)
        }
        return all(window)
    }

    func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    func eventually(_ holds: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(8)
        while !holds() {
            guard Date() < end else { return false }
            spin(0.05)
        }
        return true
    }

    /// SwiftUI says what is on the screen only to somebody who is listening.
    private static func listen(_ isOn: Bool) {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let set = dlsym(library, "_AXSSetAutomationEnabled") else { return }
        unsafeBitCast(set, to: (@convention(c) (Int32) -> Void).self)(isOn ? 1 : 0)
    }
}
#endif

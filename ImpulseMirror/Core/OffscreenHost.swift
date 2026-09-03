import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Lay a view out once, off-screen, in a real (but sceneless) window (0088).
///
/// Shared by `CatalogPrewarm` — which pays a screen's one-time SwiftUI
/// type-metadata cost quietly at launch — and
/// `AddScreenRenderTests.layoutOnce`, which measures that same cost. Kept in
/// one place on purpose: a review pass caught the two implementations having
/// already drifted (production was missing the extra `setNeedsLayout()` +
/// second `layoutIfNeeded()` pass below). Verified by experiment that the
/// omission was harmless that time — a fresh instance after the shorter
/// version still warmed in ~65ms — but there is no reason the next drift
/// would be as lucky, and no reason to maintain the same finicky UIKit dance
/// twice.
@MainActor
enum OffscreenHost {
    /// The default frame matches an iPhone's point size; both current callers
    /// use it, so it is a default rather than a required argument.
    static let deviceFrame = CGRect(x: 0, y: 0, width: 393, height: 852)

    /// Returns how long the layout pass took — CatalogPrewarm ignores it,
    /// the performance tests are built around it.
    @discardableResult
    static func layoutOnce<V: View>(_ view: V, frame: CGRect = deviceFrame) -> TimeInterval {
        #if canImport(UIKit)
        let host = UIHostingController(rootView: view)
        host.view.frame = frame
        // No `windowScene` is ever assigned, which is what keeps this window
        // from ever reaching the screen — not `isHidden`, which only governs
        // whether an on-screen window draws.
        let window = UIWindow(frame: host.view.bounds)
        window.rootViewController = host
        window.isHidden = false
        let start = Date()
        window.layoutIfNeeded()
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let took = Date().timeIntervalSince(start)
        window.isHidden = true
        window.rootViewController = nil
        return took
        #else
        return 0
        #endif
    }
}

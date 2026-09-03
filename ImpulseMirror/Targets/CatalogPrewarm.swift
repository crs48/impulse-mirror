import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#endif

/// Pays the add-a-mirror screen's one-time cost before the user asks for it
/// (0088), instead of trying to make the screen itself faster.
///
/// Measured, not assumed: two freshly-constructed `TrackedAppsView`
/// instances, laid out back to back in the same process, cost 492ms and
/// 63ms. Nothing about the data changed between them — same catalog, same
/// store, same code path — so the ~8x gap cannot be data or layout work; it
/// is Swift/SwiftUI realizing type metadata for view types (the section
/// index, the row closures, the generic `LazyVStack`/`ForEach`
/// specializations `TrackedAppsView` is built from) that it has never
/// instantiated before in this process. Ruled out first, each tested rather
/// than assumed: symbol resolution (a warm full pass costs 0.02ms and
/// forcing one shared symbol across all rows changed nothing), row count
/// (a shape-matched replica is flat at ~6ms for 10, 144 and 500 rows — the
/// `LazyVStack` virtualizes), and the catalog's own per-entry data work (a
/// process-level cache for it measured identically to not having one).
///
/// That cost is paid exactly once, by whoever presents the view first. So
/// rather than shrink it, this pays it quietly while the user is looking at
/// the home, off-screen, so the real tap lands on the ~60ms instance instead
/// of the ~500ms one.
///
/// The technique mirrors what `AddScreenRenderTests.layoutOnce` already
/// measures with: a real `UIHostingController`, given a real device-sized
/// frame, laid out inside a real (but sceneless, so never actually visible)
/// `UIWindow`. Not `.hidden()` or a zero-size frame — it is not known
/// whether SwiftUI skips layout work for either, and skipped work is a cost
/// not yet paid.
@MainActor
enum CatalogPrewarm {
    private static var done = false

    /// Idempotent — only the first call in the process does anything — and
    /// safe to call from anywhere. iOS only: `MacAppPicker` is a much
    /// smaller view tree and has not shown this cost.
    static func run(container: ModelContainer) {
        #if canImport(UIKit)
        guard !done else { return }
        done = true

        let host = UIHostingController(
            rootView: NavigationStack { TrackedAppsView() }
                .modelContainer(container))
        host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        // No `windowScene` is ever assigned, which is what keeps this window
        // from ever reaching the screen — not `isHidden`, which only governs
        // whether an on-screen window draws.
        let window = UIWindow(frame: host.view.bounds)
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        window.isHidden = true
        window.rootViewController = nil
        #endif
    }
}

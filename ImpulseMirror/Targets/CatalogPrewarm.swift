import SwiftUI
import SwiftData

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
/// the home, off-screen (`OffscreenHost`), so the real tap lands on the
/// ~60ms instance instead of the ~500ms one.
///
/// **Runs against a disposable in-memory store, not the app's real one**
/// (review pass, 0088). The type-metadata cost is process-wide and has
/// nothing to do with which store backs the `@Query` — confirmed by
/// experiment earlier in the same investigation: a raw fetch against the
/// live container costs 0.1ms and warms nothing on its own, so the store was
/// never where the cost lived. Paying an extra real disk read at launch to
/// warm something store-independent was waste with no upside.
@MainActor
enum CatalogPrewarm {
    private static var done = false

    /// Idempotent — only the first call in the process does anything — and
    /// safe to call from anywhere. iOS only: `MacAppPicker` is a much
    /// smaller view tree and has not shown this cost.
    static func run() {
        guard !done else { return }
        done = true

        guard let container = try? ModelContainer(
            for: Schema(versionedSchema: SchemaV4.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        ) else { return }

        OffscreenHost.layoutOnce(
            NavigationStack { TrackedAppsView() }.modelContainer(container))
    }
}

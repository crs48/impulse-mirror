import SwiftUI
import SwiftData

/// Pays the add-a-mirror screen's one-time costs before the user asks for it
/// (0088), instead of trying to make the screen itself faster.
///
/// **Two separate costs, paid here together.**
///
/// 1. **SwiftUI view-type metadata.** Two freshly-constructed
///    `TrackedAppsView` instances, laid out back to back in the same
///    process, cost 492ms and 63ms. Nothing about the data changed between
///    them — same catalog, same store, same code path — so the ~8x gap
///    cannot be data or layout work; it is Swift/SwiftUI realizing type
///    metadata for view types (the section index, the row closures, the
///    generic `LazyVStack`/`ForEach` specializations `TrackedAppsView` is
///    built from) that it has never instantiated before in this process.
///    Paid once, by whoever presents the view first, so this pays it
///    quietly off-screen (`OffscreenHost`) instead.
/// 2. **Per-app symbol resolution.** `SchemeRegistry.displaySymbol` caches
///    each symbol name after its first `UIImage(systemName:)` call, but a
///    name never becomes cached until some row actually asks for it — and
///    only the ~24 rows a `LazyVStack` lays out at rest ever ask, during
///    `run()`'s own hidden layout below. Search reveals rows further down
///    the alphabet as you type, so *typing* was where most first-time
///    resolutions actually landed: not a single stall, but one scattered
///    across a whole search session, worst on a freshly-launched process
///    and gone on any reopen once every name had been asked for once. This
///    reads exactly like the "first search only, fine on reopen" symptom
///    reported against this screen, and a device test confirmed it: with
///    every row's real icon replaced by one fixed placeholder (so nothing
///    per-row ever called `displaySymbol`), the lag was gone. **Corrects an
///    earlier claim in this same file** that symbol resolution had been
///    ruled out — it had only been ruled out as a *steady-state layout*
///    cost, measured in a way later shown not to model live typing at all;
///    it was never tested as a *first-resolution* cost, which is what this
///    actually was.
///
/// Both costs are paid exactly once, by whoever pays them first. So rather
/// than shrink either, this pays both quietly while the user is looking at
/// the home, so the real tap lands on the warm version of the screen.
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

        // Every catalog symbol, not just the ~24 the hidden layout below
        // will ask for on its own — that gap is precisely what left search
        // paying resolution costs mid-keystroke. Cheap and safe to call
        // redundantly: `displaySymbol` checks its cache first.
        for entry in SchemeRegistry.known {
            _ = SchemeRegistry.displaySymbol(entry.symbol, fallback: entry.category.fallbackSymbol)
        }

        guard let container = try? ModelContainer(
            for: Schema(versionedSchema: SchemaV4.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        ) else { return }

        OffscreenHost.layoutOnce(
            NavigationStack { TrackedAppsView() }.modelContainer(container))
    }
}

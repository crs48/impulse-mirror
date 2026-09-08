import SwiftUI
import SwiftData

/// Pays the add-a-mirror screen's one-time SwiftUI cost before the user asks
/// for it (0088), instead of trying to make the screen itself faster.
///
/// Two freshly-constructed `TrackedAppsView` instances, laid out back to
/// back in the same process, cost 492ms and 63ms. Nothing about the data
/// changed between them — same catalog, same store, same code path — so the
/// ~8x gap cannot be data or layout work; it is Swift/SwiftUI realizing type
/// metadata for view types (the section index, the row closures, the
/// generic `LazyVStack`/`ForEach` specializations `TrackedAppsView` is built
/// from) that it has never instantiated before in this process. Paid once,
/// by whoever presents the view first, so this pays it quietly off-screen
/// (`OffscreenHost`) instead.
///
/// **This file used to also warm every catalog symbol here** — a real,
/// device-confirmed fix for search lag caused by `SchemeRegistry
/// .displaySymbol`'s per-name first-resolution cost landing mid-keystroke.
/// It is gone because the cause it worked around is gone: `TrackedAppsView`
/// no longer draws a per-app icon at all (0088 review — a letter or symbol
/// avatar was decoration with nowhere to point in a list already sorted and
/// sectioned by first letter; see `CatalogRow`'s doc). Nothing in this
/// screen calls `displaySymbol` any more, so there is nothing left to warm.
/// If a per-app icon ever comes back to this screen, that fix's reasoning —
/// preserved in git history on this file — is exactly what to re-apply.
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

        // The LIVE version (0090). This said `SchemaV4` until styles froze V4
        // with nested copies of the models; from that moment the container
        // held `SchemaV4.Target` while the view laid out into it queries the
        // live `Target`, so the prewarm either trapped or warmed nothing.
        // Same trap the window backfill hit in the same change: name the
        // version you mean, and the live one has a name too.
        guard let container = try? ModelContainer(
            for: Schema(versionedSchema: SchemaV6.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        ) else { return }

        OffscreenHost.layoutOnce(
            NavigationStack { TrackedAppsView() }.modelContainer(container))
    }
}

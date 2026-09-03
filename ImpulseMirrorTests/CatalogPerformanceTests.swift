import XCTest
import SwiftData
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
@testable import ImpulseMirror

/// Where the add screen's time goes (0061). Written because "it feels slow to
/// load" deserves a number before a fix.
@MainActor
final class CatalogPerformanceTests: XCTestCase {

    /// The suspected cost: resolving every row's symbol means constructing a
    /// UIImage per app, and the picker does it for the whole catalog every time
    /// its body runs — which is every keystroke while searching.
    func testSymbolResolutionCostForTheWholeCatalog() {
        #if canImport(UIKit)
        let entries = SchemeRegistry.known
        for entry in entries {   // warm every name once, as scrolling would
            _ = SchemeRegistry.displaySymbol(entry.symbol, fallback: entry.category.fallbackSymbol)
        }
        let start = Date()
        var sink = 0
        for _ in 0..<10 {
            for entry in entries {
                sink += SchemeRegistry.displaySymbol(entry.symbol,
                                                     fallback: entry.category.fallbackSymbol).count
            }
        }
        let perPass = Date().timeIntervalSince(start) / 10
        XCTAssertGreaterThan(sink, 0)
        print("symbol resolution: \(String(format: "%.2f", perPass * 1000))ms per full catalog pass")
        // Loose bound on purpose, and be precise about what it can see. A warm
        // pass costs ~0.03ms through the dictionary; deleting the dictionary
        // would leave ~0.2ms, because `UIImage(systemName:)` memoizes a name it
        // has already rendered. So this does NOT detect the cache being
        // removed — measured warm, both sides are far under the bound. What it
        // catches is resolution becoming genuinely expensive *per call*, which
        // is the only way a warm pass reaches 10ms.
        //
        // The cache's real value is on the cold path — 145 first-time-per-name
        // resolutions cost 17ms warm-simulator and 160ms cold — and that is
        // guarded by counting, not timing, in
        // `AddScreenRenderTests.testAddScreenPresentationResolvesOnlyTheRowsOnScreen`.
        XCTAssertLessThan(perPass, 0.010,
                          "symbol resolution regressed to \(perPass * 1000)ms per warm pass; "
                          + "is resolution doing real work per call now?")
        #endif
    }

    /// The comparison: the same loop reading the stored string and doing no
    /// image lookup at all.
    func testRawSymbolAccessCostForComparison() {
        let entries = SchemeRegistry.known
        let start = Date()
        var sink = 0
        for _ in 0..<10 {
            for entry in entries { sink += entry.symbol.count }
        }
        let perPass = Date().timeIntervalSince(start) / 10
        XCTAssertGreaterThan(sink, 0)
        print("raw access:         \(String(format: "%.2f", perPass * 1000))ms per full catalog pass")
    }

    func testSectioningCost() {
        struct Row { let name: String }
        let rows = SchemeRegistry.known.map { Row(name: $0.name) }
        let start = Date()
        for _ in 0..<10 {
            _ = AppSearch.sections(rows, name: \.name, query: "")
        }
        let perPass = Date().timeIntervalSince(start) / 10
        print("sectioning:         \(String(format: "%.2f", perPass * 1000))ms per full catalog pass")
    }
}

/// Timing the screen itself, not its parts (2026-08-05).
///
/// Written after the symbol theory failed: `UIImage(systemName:)` looked like a
/// 272ms stall, but that was the process-wide SF Symbols warm-up landing on
/// whichever test touched it first. Warm, the whole catalog resolves in 0.2ms,
/// and in the app the home screen has already paid the warm-up. Sectioning is
/// under a millisecond. None of the pieces account for "a few seconds", so the
/// cost has to be in building and laying out the view — measure that directly.
///
/// ## Why nothing here asserts on a wall-clock millisecond count (2026-08-10)
///
/// It used to. `testFirstLayoutOfTheAddScreen` asserted that the first
/// presentation came in under one second, and on GitHub's shared macOS runners
/// that assertion failed on code it had just passed on:
///
/// | App CI run | first presentation |
/// |---|---|
/// | 31425695591 | 0.624s — passed |
/// | 31426602776, same tree, minutes later | 1.016s — failed |
///
/// The obvious fix — raise the budget — deletes the guard, so the budget was
/// measured instead. Two things came out of it, both fatal to an absolute
/// bound on a cold measurement:
///
/// 1. **The cold path's noise is as large as the regression it guards.** The
///    same first presentation, unchanged, measures 85ms, 92ms and 221ms across
///    three local runs. Its ingredients are no better: resolving the catalog's
///    145 symbol names for the first time costs 17ms on a warm simulator and
///    160ms on a cold one — a 9x swing in the *regression itself*. No
///    threshold separates a 1.7x regression from a 2.6x measurement error.
/// 2. **Normalizing does not rescue it.** Dividing by a catalog-free control
///    laid out in the same process, milliseconds earlier, gives ratios of
///    4.73, 5.29 and 11.55 on identical code. The cold sample's variance is
///    not runner speed — which would divide out — but which of the process's
///    one-time costs happen to land on whichever view goes first.
///
/// Steady-state measurements, by contrast, are stable to a few percent, and a
/// count is stable to zero percent. So the guard was split in two and neither
/// half is a stopwatch pointed at a cold path:
///
/// - `testAddScreenPresentationResolvesOnlyTheRowsOnScreen` asks the original
///   question — is whole-catalog work back on the load path? — by **counting**
///   resolutions rather than timing them. It is exact on any machine, and it
///   is strictly more sensitive than the stopwatch was: it fails even on a
///   simulator warm enough for the regression to cost 0.2ms.
/// - `testSteadyStateLayoutAgainstACatalogFreeReplica` keeps a timing signal,
///   **relative** to a structurally identical replica with no catalog in it,
///   measured in the same process. Runner speed divides out.
///
/// The cold number is still printed — it is what anyone investigating this
/// screen actually reads — but from inside the count test, which owns the
/// process's one genuine first presentation. `testFirstLayoutOfTheAddScreen`
/// itself is gone: once the count test sorted ahead of it, the number it
/// printed under "first ever presentation" was a warm layout.
@MainActor
final class AddScreenRenderTests: XCTestCase {

    #if canImport(UIKit)

    /// The add screen's structure with none of its catalog: ScrollViewReader /
    /// ZStack / ScrollView / LazyVStack, sections with `.id()` headers, a
    /// symbol and a label per row.
    ///
    /// The phantom `Tag` is load-bearing. It makes each instantiation a
    /// *distinct SwiftUI view type*, so laying one out to warm the process
    /// leaves the next one still cold — which is the only way to compare a
    /// first presentation against anything.
    private struct ReplicaScreen<Tag>: View {
        let rows: Int
        var body: some View {
            ScrollViewReader { _ in
                ZStack(alignment: .trailing) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(0..<rows, id: \.self) { i in
                                Section {
                                    HStack {
                                        Image(systemName: "app").frame(width: 44, height: 44)
                                        Text("Row \(i)")
                                        Spacer()
                                    }
                                    .frame(minHeight: 56)
                                } header: {
                                    Text("Row \(i)").id(i)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private enum WarmUpTag {}
    private enum ControlTag {}

    private func container() throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// Present a view in a real window at iPhone size and time its layout.
    ///
    /// Delegates to `OffscreenHost` (review pass, 0088) rather than keeping
    /// its own copy of the UIKit dance: this file and `CatalogPrewarm` had
    /// already drifted once (production omitted the `setNeedsLayout()` +
    /// second `layoutIfNeeded()` pass below) before anyone noticed. One
    /// implementation now, so the two literally cannot diverge again.
    private func layoutOnce<V: View>(_ view: V) -> TimeInterval {
        OffscreenHost.layoutOnce(view)
    }

    /// Everything the app has already paid for by the time you reach this
    /// screen: the symbol subsystem is warm and SwiftUI has hosted a view.
    ///
    /// Deliberately warms only five *generic* symbol names, never the
    /// catalog's. Warming the catalog's names would make the regression these
    /// tests exist for cost nothing.
    private func warmTheProcess(_ container: ModelContainer) {
        for name in ["circle", "square", "gear", "house", "chart.bar"] {
            _ = UIImage(systemName: name)
        }
        _ = UIHostingController(rootView: Text("warm").padding()).view.layer
        _ = layoutOnce(ReplicaScreen<WarmUpTag>(rows: SchemeRegistry.known.count)
                        .modelContainer(container))
    }

    // MARK: The guard

    /// **The guard the timing assertion used to be.** Opening the add screen
    /// must resolve the symbols for the rows on screen, not for the catalog.
    ///
    /// This is the regression that was found and fixed on 2026-08-05:
    /// resolution ran for every entry at once, in a lazy static built on the
    /// first body evaluation, to answer a question about the dozen rows
    /// visible. It cost a median 322ms against 191ms on the real screen.
    ///
    /// Asked as a count it needs no budget, no headroom and no tolerance for a
    /// busy runner — and it catches the regression even in the conditions that
    /// hid it from the stopwatch, on a simulator warm enough that resolving
    /// all 145 names costs a fifth of a millisecond.
    ///
    /// **The name is load-bearing.** The regression is once-per-process work,
    /// so it is only visible to whoever presents the add screen first, and
    /// XCTest runs a class's tests alphabetically — `testAdd…` sorts ahead of
    /// the rest of this class. The first draft was called
    /// `testFirstPresentation…`, which sorted *after* a test that had already
    /// presented the screen and built the lazy static; with the regression
    /// deliberately reintroduced, it stayed green. Hence both the name and the
    /// precondition below, so the next person gets a failure rather than a
    /// false pass.
    func testAddScreenPresentationResolvesOnlyTheRowsOnScreen() throws {
        // Nothing may have resolved a catalog symbol yet — not in this class
        // and not in another one. `AppSearchTests` resolves the whole catalog
        // and sorts after this file by a single letter; if that ever stops
        // being true, this fails loudly rather than measuring an already-warm
        // cache and reporting a clean bill of health.
        XCTAssertEqual(SchemeRegistry.resolvedSymbolCount, 0,
                       "something resolved catalog symbols before this test ran, so a "
                       + "once-per-process regression is no longer observable. This test has "
                       + "to be the first thing in the bundle to present the add screen.")

        let container = try container()
        warmTheProcess(container)

        // The one genuine first presentation in the process belongs to this
        // test, so this is also the only place the cold number can honestly be
        // printed. Printed, not asserted — it is the number someone
        // investigating this screen wants to read, and the number nothing
        // should ever be judged on. (A second test used to present the screen
        // and print this under the heading "first ever presentation". Once the
        // count test sorted ahead of it, it was reporting a warm layout under
        // a cold label.)
        let cold = layoutOnce(NavigationStack { TrackedAppsView() }.modelContainer(container))

        let resolved = SchemeRegistry.resolvedSymbolCount
        let catalog = SchemeRegistry.known.count
        print("add screen, first ever presentation: \(String(format: "%.1f", cold * 1000))ms")
        print("add screen resolved \(resolved) of \(catalog) catalog symbols on presentation")

        // A lower bound too, or the guard passes for the wrong reason: a
        // change that stopped rows rendering at all under this harness would
        // otherwise read as a perfect result.
        XCTAssertGreaterThan(resolved, 0,
                             "no symbols resolved at all — the harness stopped rendering rows, "
                             + "so the upper bound below is not measuring anything")

        // And a sanity check on the other side: the bound below only
        // discriminates while the catalog is much larger than a screenful.
        XCTAssertGreaterThan(catalog, 120,
                             "the catalog shrank to \(catalog); the bound below no longer "
                             + "separates a screenful of rows from all of them")

        // 852pt of screen over 56pt rows is ~15 rows, and SwiftUI builds a
        // screen or so beyond the viewport: 24 in practice. The bound is
        // generous against that — it is a count, so it does not drift with
        // runner load, and the failure being guarded resolves every entry in
        // the catalog rather than sixty of them.
        XCTAssertLessThan(resolved, 60,
                          "opening the add screen resolved \(resolved) of \(catalog) symbols; "
                          + "is per-catalog work back on the load path?")

        // The mechanism `CatalogPrewarm` (0088) exists to exploit: a fresh
        // presentation of the same view type, once one has already run, is
        // dramatically cheaper — Swift/SwiftUI has already paid the one-time
        // cost of realizing its type metadata. `cold` above already spent
        // that cost, which is what this asserts against: if a THIRD
        // presentation were still expensive, the type would not actually be
        // staying warm, and prewarming at launch would buy nothing.
        //
        // Through the production entry point, not a raw duplicate
        // construction — `CatalogPrewarm.run` is a fire-and-forget, idempotent
        // function with no reset hook, so this is the only place in the suite
        // that can call it and see it do real work rather than hit its own
        // `done` guard immediately. It cannot isolate "CatalogPrewarm alone
        // caused the drop" (`cold` already paid the tax by the time this
        // runs) — only a true cold start could, and that slot belongs to
        // `cold`. What this catches is the entry point breaking, crashing, or
        // silently building the wrong view.
        //
        // Takes no container of its own since review pass 0088: it warms
        // against a disposable in-memory store, not this test's `container`
        // — and `afterPrewarm` below is measured against `container` anyway,
        // so this also stands as evidence the warm-up is store-independent,
        // which is the whole premise `CatalogPrewarm`'s doc comment rests on.
        CatalogPrewarm.run()
        let afterPrewarm = layoutOnce(NavigationStack { TrackedAppsView() }.modelContainer(container))
        print("add screen, after CatalogPrewarm.run: \(String(format: "%.1f", afterPrewarm * 1000))ms")

        XCTAssertGreaterThan(cold, afterPrewarm * 2,
                            "a fresh presentation (\(String(format: "%.1f", afterPrewarm * 1000))ms) "
                            + "is no longer much cheaper than the first "
                            + "(\(String(format: "%.1f", cold * 1000))ms); the one-time cost "
                            + "CatalogPrewarm exists to absorb may be gone (nothing to fix, delete "
                            + "CatalogPrewarm), or CatalogPrewarm is not warming the real view type "
                            + "any more (something to fix)")
    }

    /// The timing half, kept honest by measuring **relatively**.
    ///
    /// The add screen's steady-state layout against a catalog-free replica of
    /// its own structure, both measured in this process, moments apart. Runner
    /// speed cancels: a machine three times slower moves both numbers.
    ///
    /// Best-of-N on each side rather than a mean or a median, because the
    /// failure mode is work being *added* to every body evaluation, which
    /// raises the floor. The fastest sample of each is the one least polluted
    /// by whatever else the runner was doing.
    ///
    /// This is the half that sees per-presentation regressions — a second walk
    /// of the catalog per keystroke, a sort that stopped being hoisted. It
    /// does not see one-time work; that is the count test above.
    func testSteadyStateLayoutAgainstACatalogFreeReplica() throws {
        let container = try container()
        let rows = SchemeRegistry.known.count
        warmTheProcess(container)

        // Both view types warm before either is timed, so neither sample
        // carries the cost of SwiftUI meeting it for the first time. The
        // replica gets the same `NavigationStack` wrapper as the screen it is
        // being compared against — the ratio is only meaningful if the two
        // sides differ in the catalog and nothing else.
        let addScreen = NavigationStack { TrackedAppsView() }.modelContainer(container)
        let replica = NavigationStack { ReplicaScreen<ControlTag>(rows: rows) }
            .modelContainer(container)
        _ = layoutOnce(addScreen)
        _ = layoutOnce(replica)

        let samples = 5
        let add = (0..<samples).map { _ in layoutOnce(addScreen) }.min() ?? 0
        let control = (0..<samples).map { _ in layoutOnce(replica) }.min() ?? 0
        let ratio = add / control

        print("steady-state add screen: \(String(format: "%.1f", add * 1000))ms, "
              + "catalog-free replica (\(rows) rows): \(String(format: "%.1f", control * 1000))ms, "
              + "ratio \(String(format: "%.2f", ratio))")

        XCTAssertGreaterThan(control, 0, "the control measured zero; the ratio below is meaningless")

        // Measured 2.14, 2.29 and 2.34 on an idle machine — and 2.25 with all
        // ten cores pinned by a busy loop, which is the whole point: the
        // milliseconds it is made of moved and the ratio did not. The ceiling
        // is roughly double the observed value: loose enough that drift never
        // trips it, tight enough that a second walk of the catalog does.
        XCTAssertLessThan(ratio, 6.0,
                          "the add screen now costs \(String(format: "%.1f", ratio))x a "
                          + "catalog-free screen of the same shape and row count "
                          + "(was ~2.3x); is per-catalog work running on every body evaluation?")
    }

    // MARK: Instrumentation — printed, not asserted

    /// Is the `LazyVStack` virtualizing? The add screen's exact structure with
    /// synthetic rows, laid out at three sizes. If first layout scales with the
    /// row count, the list is building rows nobody can see.
    func testLayoutCostScalesOrDoesNotWithRowCount() {
        for name in ["circle", "square", "gear"] { _ = UIImage(systemName: name) }

        func layout(rows: Int) -> TimeInterval {
            layoutOnce(ReplicaScreen<ControlTag>(rows: rows))
        }

        _ = layout(rows: 10)   // warm SwiftUI's machinery for this view type
        for count in [10, 144, 500] {
            print("replica layout, \(count) rows: \(String(format: "%.1f", layout(rows: count) * 1000))ms")
        }
    }

    #endif
}

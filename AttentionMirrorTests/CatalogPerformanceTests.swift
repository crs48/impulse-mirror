import XCTest
import SwiftData
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
@testable import AttentionMirror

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
        // The cache turns a per-row image lookup into a dictionary hit. Loose
        // bound on purpose: this guards against the cache being removed, not
        // against a millisecond of drift on a busy machine.
        XCTAssertLessThan(perPass, 0.010,
                          "symbol resolution regressed to \(perPass * 1000)ms; is the cache gone?")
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
@MainActor
final class AddScreenRenderTests: XCTestCase {

    #if canImport(UIKit)
    private func container() throws -> ModelContainer {
        let schema = Schema([Reach.self, Target.self, WebTarget.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    func testFirstLayoutOfTheAddScreen() throws {
        // Everything the app has already done by the time you reach this
        // screen, paid before the clock starts: the store is open and the
        // symbol subsystem is warm.
        let container = try container()
        for name in ["circle", "square", "gear", "house", "chart.bar"] {
            _ = UIImage(systemName: name)
        }
        _ = UIHostingController(rootView: Text("warm").padding()).view.layer

        func present() -> TimeInterval {
            let view = NavigationStack { TrackedAppsView() }.modelContainer(container)
            let host = UIHostingController(rootView: view)
            host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            let window = UIWindow(frame: host.view.bounds)
            window.rootViewController = host
            window.isHidden = false
            let start = Date()
            window.layoutIfNeeded()
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            let took = Date().timeIntervalSince(start)
            window.isHidden = true; window.rootViewController = nil
            return took
        }

        // Two separate presentations, so the one-time cost of SwiftUI meeting
        // this view type is separated from what opening the screen costs every
        // time after. "Slow the first time, fine afterwards" is the former.
        let first = present()
        let again = present()
        print("add screen, first ever presentation: \(String(format: "%.1f", first * 1000))ms")
        print("add screen, presented again:         \(String(format: "%.1f", again * 1000))ms")

        // Loose by an order of magnitude on purpose: a shared CI machine is
        // noisy and the point is to catch whole-catalog work creeping back
        // onto the first body evaluation, not to police milliseconds. The
        // eager cache this replaced ran a median 322ms here.
        XCTAssertLessThan(first, 1.0,
                          "opening the add screen for the first time cost "
                          + "\(Int(first * 1000))ms; is per-catalog work back on the load path?")
    }

    /// Is the `LazyVStack` virtualizing? A replica of the add screen's exact
    /// structure — ScrollViewReader / ZStack / ScrollView / LazyVStack, sections
    /// with `.id()` headers — laid out at three sizes. If first layout scales
    /// with the row count, the list is building rows nobody can see.
    func testLayoutCostScalesOrDoesNotWithRowCount() {
        for name in ["circle", "square", "gear"] { _ = UIImage(systemName: name) }

        func layout(rows: Int) -> TimeInterval {
            let items = (0..<rows).map { "Row \($0)" }
            let view = ScrollViewReader { _ in
                ZStack(alignment: .trailing) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(items, id: \.self) { item in
                                Section {
                                    HStack {
                                        Image(systemName: "app").frame(width: 44, height: 44)
                                        Text(item)
                                        Spacer()
                                    }
                                    .frame(minHeight: 56)
                                } header: {
                                    Text(item).id(item)
                                }
                            }
                        }
                    }
                }
            }
            let host = UIHostingController(rootView: view)
            host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            let window = UIWindow(frame: host.view.bounds)
            window.rootViewController = host
            window.isHidden = false
            let start = Date()
            window.layoutIfNeeded()
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            let took = Date().timeIntervalSince(start)
            window.isHidden = true; window.rootViewController = nil
            return took
        }

        _ = layout(rows: 10)   // warm SwiftUI's machinery for this view type
        for count in [10, 144, 500] {
            print("replica layout, \(count) rows: \(String(format: "%.1f", layout(rows: count) * 1000))ms")
        }
    }

    private func layoutOnce<V: View>(_ view: V) -> TimeInterval {
        let host = UIHostingController(rootView: view)
        host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        let window = UIWindow(frame: host.view.bounds)
        window.rootViewController = host
        window.isHidden = false
        let start = Date()
        window.layoutIfNeeded()
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let took = Date().timeIntervalSince(start)
        window.isHidden = true; window.rootViewController = nil
        return took
    }


    #endif
}

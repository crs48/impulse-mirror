import XCTest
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
        _ = SchemeRegistry.symbol(for: entries[0])   // pay the one-time build first
        let start = Date()
        var sink = 0
        for _ in 0..<10 {
            for entry in entries { sink += SchemeRegistry.symbol(for: entry).count }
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

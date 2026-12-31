#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import ImpulseMirror

/// The row of the home and of the Overview where it is narrow (0094). Two
/// features had each found a way to keep a long name and a count out of each
/// other's way; this is what the one way has to do for both.
@MainActor
final class AppRowTests: XCTestCase {
    /// A card's width on the narrowest phone there is.
    private let narrow = 320 - 2 * Tokens.gutter

    private func height(_ row: AppRow, _ type: DynamicTypeSize) -> CGFloat {
        UIHostingController(rootView: row.dynamicTypeSize(type))
            .sizeThatFits(in: CGSize(width: narrow, height: .greatestFiniteMagnitude)).height
    }

    /// The home broke "Instagram" in two beside "14 today" at the ordinary text
    /// size, and in three at a larger one. A name that is broken makes its row
    /// taller than the row of a short one.
    func testNoNameIsBrokenAndTheRowsOfACardAgree() {
        for type in [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility2] {
            let home = height(AppRow(name: "X", detail: "1 today"), type)
            XCTAssertEqual(height(AppRow(name: "Instagram", detail: "205 today", rollsDetail: true), type), home,
                           "\(type)")
            XCTAssertEqual(height(AppRow(name: "YouTube", detail: "Paused"), type), home, "\(type)")
            let overview = height(AppRow(name: "X", detail: "1", accessory: .none), type)
            XCTAssertEqual(height(AppRow(name: "Instagram", detail: "12,345", accessory: .none), type), overview,
                           "\(type)")
        }
    }

    /// Side by side as long as there is room for it, and then one under the other:
    /// a count, and the home's mark for a mirror that still needs setting up.
    func testTheDetailGoesUnderTheNameWhenThereIsNoRoomBesideIt() {
        for row in [AppRow(name: "X", detail: "1 today"), AppRow(name: "X", detailSymbol: "exclamationmark.circle")] {
            XCTAssertEqual(height(row, .large), height(AppRow(name: "X"), .large))
            XCTAssertGreaterThan(height(row, .accessibility1), height(AppRow(name: "X"), .accessibility1))
        }
    }

    /// A rolling count asks for much more width than it needs, and the name paid
    /// for it: one character a line, and the rest of the card pushed down the
    /// screen (2026-09-08). Nothing may move while it rolls.
    func testARollingCountKeepsTheRowStill() throws {
        let count = Count()
        let window = UIWindow(windowScene: try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.frame = CGRect(x: 0, y: 0, width: 320, height: 600)
        window.rootViewController = UIHostingController(rootView: CountingRow(count: count).frame(width: narrow))
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let still = count.heights
        XCTAssertEqual(still.count, 1)

        // None of these is wider than two digits, so the name has the same room.
        for value in [9, 88, 0, 41] {
            count.value = value
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertEqual(count.heights, still, "the row changed its height while its count rolled")
    }

    @Observable
    final class Count {
        var value = 14
        /// Every height the row has had, in order and without repeats.
        var heights: [CGFloat] = []
    }

    /// With a name long enough to be on two lines, which is where a point less
    /// room would show.
    private struct CountingRow: View {
        let count: Count

        var body: some View {
            AppRow(name: "The Lord of the Rings", detail: "\(count.value) today", rollsDetail: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { count.heights.append($0) }
        }
    }
}
#endif

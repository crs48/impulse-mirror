import XCTest
import SwiftUI
@testable import AttentionMirror

/// The design system's non-visual contracts (0060): the dot plot's
/// accessibility sentence, and the promise that the wrapped costume is
/// unaffected by the app's appearance.
@MainActor
final class DesignSystemTests: XCTestCase {

    // MARK: - DotPlot speaks a sentence, not 23 dots

    func testDotPlotSummaryIsASentenceWithTotalAndPeak() {
        var hourly = Array(repeating: 0, count: 24)
        hourly[9] = 1; hourly[14] = 6; hourly[18] = 2
        let summary = DotPlot.summary(hourly)
        XCTAssertTrue(summary.hasPrefix("Reached 9 times today, most between "), summary)
        XCTAssertTrue(summary.hasSuffix("."), summary)
        // The whole day is one utterance, not one per mark.
        XCTAssertLessThan(summary.count, 90, summary)
    }

    func testDotPlotSummarySaysOnceForASingleReach() {
        var hourly = Array(repeating: 0, count: 24)
        hourly[7] = 1
        XCTAssertTrue(DotPlot.summary(hourly).hasPrefix("Reached once today"),
                      DotPlot.summary(hourly))
    }

    func testDotPlotSummaryOnAQuietDay() {
        XCTAssertEqual(DotPlot.summary(Array(repeating: 0, count: 24)),
                       "No reaches today.")
    }

    /// Reaches outside the shown window render in the muted gutters, so the
    /// plot never under-counts the day it summarizes.
    func testDotPlotSummaryCountsOutOfWindowReaches() {
        var hourly = Array(repeating: 0, count: 24)
        hourly[3] = 2; hourly[12] = 1; hourly[23] = 4
        XCTAssertTrue(DotPlot.summary(hourly).hasPrefix("Reached 7 times today"),
                      DotPlot.summary(hourly))
    }

    /// 0073 — the plot is drawn for whichever day the home is showing, so its
    /// one utterance has to name that day rather than assuming today.
    func testDotPlotSummaryNamesTheDayItWasGiven() {
        var hourly = Array(repeating: 0, count: 24)
        hourly[14] = 3
        XCTAssertTrue(DotPlot.summary(hourly, when: "yesterday")
                          .hasPrefix("Reached 3 times yesterday, most between "),
                      DotPlot.summary(hourly, when: "yesterday"))
        XCTAssertEqual(DotPlot.summary(Array(repeating: 0, count: 24), when: "on Saturday"),
                       "No reaches on Saturday.")
    }

    /// 0073 — an hour past the cap draws eight dots and a plus, so the summary
    /// is the only place the real number survives. It must be the real number.
    func testDotPlotSummaryReportsAnOverCapHourInFull()  {
        var hourly = Array(repeating: 0, count: 24)
        hourly[14] = 19
        let summary = DotPlot.summary(hourly)
        XCTAssertTrue(summary.hasPrefix("Reached 19 times today"), summary)
    }

    // MARK: - The wrapped costume ignores the app's appearance

    #if canImport(UIKit)
    /// The share PNG is the artifact: WrappedCardFace pins itself to dark, so
    /// rendering it under a light *or* dark ambient scheme must produce the
    /// same bytes. This is the guard on 0060's "wrapped is exempt" rule.
    func testWrappedCardRendersIdenticallyInBothAppearances() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let deck = CardDeck.template(for: digest)
        let entry = try XCTUnwrap(deck.manifest.first)
        let copy = try XCTUnwrap(deck.copy(for: entry))
        let card = ResolvedCard(entry: entry, copy: copy,
                                archetype: deck.archetype, digest: digest)

        // Hosted in a window with an overridden interface style, not just
        // `.environment(\.colorScheme,)`: the environment value alone never
        // reaches the trait collection, so an ImageRenderer here would
        // resolve both passes identically and the assertion could not fail.
        func png(_ scheme: ColorScheme) throws -> Data {
            let view = WrappedCardFace(card: card, corner: 0)
                .frame(width: 320, height: 560)
                .environment(\.colorScheme, scheme)
            let host = UIHostingController(rootView: view)
            host.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
            host.safeAreaRegions = []
            host.view.frame = CGRect(x: 0, y: 0, width: 320, height: 560)

            let window = UIWindow(frame: host.view.bounds)
            window.overrideUserInterfaceStyle = host.overrideUserInterfaceStyle
            window.rootViewController = host
            window.isHidden = false
            window.layoutIfNeeded()
            defer { window.isHidden = true; window.rootViewController = nil }

            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            return UIGraphicsImageRenderer(size: host.view.bounds.size, format: format)
                .pngData { _ in host.view.drawHierarchy(in: host.view.bounds,
                                                        afterScreenUpdates: true) }
        }

        XCTAssertEqual(try png(.light), try png(.dark),
                       "the wrapped costume must not follow the app's appearance")
    }
    #endif
}

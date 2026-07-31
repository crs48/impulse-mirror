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

    /// Reaches outside the shown window fold into the edge columns, so the
    /// plot never under-counts the day it summarizes.
    func testDotPlotSummaryCountsOutOfWindowReaches() {
        var hourly = Array(repeating: 0, count: 24)
        hourly[3] = 2; hourly[12] = 1; hourly[23] = 4
        XCTAssertTrue(DotPlot.summary(hourly).hasPrefix("Reached 7 times today"),
                      DotPlot.summary(hourly))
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

        func png(_ scheme: ColorScheme) throws -> Data {
            let view = WrappedCardFace(card: card, corner: 0)
                .frame(width: 320, height: 560)
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return try XCTUnwrap(renderer.uiImage?.pngData())
        }

        XCTAssertEqual(try png(.light), try png(.dark),
                       "the wrapped costume must not follow the app's appearance")
    }
    #endif
}

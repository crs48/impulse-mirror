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

    /// 0073 — an hour past the cap draws eight dots and no marker, so the
    /// summary is the ONLY place the real number survives. It must be the real
    /// number.
    func testDotPlotSummaryReportsAnOverCapHourInFull()  {
        var hourly = Array(repeating: 0, count: 24)
        hourly[14] = 19
        let summary = DotPlot.summary(hourly)
        XCTAssertTrue(summary.hasPrefix("Reached 19 times today"), summary)
    }

    // MARK: - The logo mark resolves

    #if canImport(UIKit)
    /// `MirrorMark` names its artwork with a string, and a string is the one
    /// kind of reference the compiler will not check: rename the imageset, or
    /// let a stray `git mv` take the SVG with it, and the mark silently renders
    /// as nothing at all. SwiftUI's `Image` has no failable path to assert on,
    /// so this asks UIKit the same question about the same catalog.
    func testTheLogoMarkIsInTheAssetCatalog() throws {
        XCTAssertNotNil(UIImage(named: "MirrorMark"),
                        "MirrorMark.imageset is missing or renamed; MirrorMark "
                        + "would render empty")
    }

    /// The two properties in its `Contents.json` that make the mark usable on
    /// both grounds. Template rendering is the load-bearing one: without it the
    /// artwork ships its own `#1d1d1f` stroke, which is `ink900` — correct by
    /// day, invisible at night, and a failure no light-mode screenshot catches.
    func testTheLogoMarkIsATemplateAndKeepsItsVector() throws {
        let image = try XCTUnwrap(UIImage(named: "MirrorMark"))
        XCTAssertEqual(image.renderingMode, .alwaysTemplate,
                       "the mark must tint with foregroundStyle, or it vanishes "
                       + "against the night ground")
        XCTAssertTrue(image.isSymbolImage || image.imageAsset != nil,
                      "the mark should resolve through the catalog, not a bare file")
    }
    #endif

    // MARK: - The pattern graph ships design's own SVG, in both appearances

    #if canImport(UIKit)
    func testThePatternGraphIsInTheAssetCatalog() {
        XCTAssertNotNil(UIImage(named: "PatternGraph"),
                        "PatternGraph.imageset is missing or renamed")
    }

    /// The graph is two-coloured, so it cannot be a template — it ships a
    /// light file and a dark one that differ by a single ink substitution.
    /// Drop in a redrawn SVG and forget to regenerate the dark variant and the
    /// catalog silently serves the light one in both, which puts `#1d1d1f`
    /// dots on the night ground where they are invisible. Nothing else would
    /// catch that: it builds, it renders, and it is only wrong at night.
    func testThePatternGraphHasADistinctDarkVariant() throws {
        func render(_ style: UIUserInterfaceStyle) throws -> Data {
            let image = try XCTUnwrap(UIImage(named: "PatternGraph", in: nil,
                                              compatibleWith: UITraitCollection(userInterfaceStyle: style)))
            return try XCTUnwrap(image.pngData())
        }
        XCTAssertNotEqual(try render(.light), try render(.dark),
                          "the dark variant is missing; the ink would vanish at night")
    }
    #endif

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

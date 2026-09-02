import XCTest
import SwiftUI
@testable import ImpulseMirror

/// The tile grid's colour rules (0072).
///
/// These guard a failure that has no symptom in code and none in a build: the
/// grid just looks muddy. It shipped once — `globe` and `gamecontroller` were
/// the same hex, because there were eight tints for nine tiles.
@MainActor
final class OnboardingArtTests: XCTestCase {

    #if canImport(UIKit)
    /// Resolved sRGB components for a tint, in a given appearance.
    ///
    /// Resolved through `Color.resolve(in:)` with the scheme set on the
    /// environment, which is the only route that actually varies.
    ///
    /// Two plausible-looking ways do not work, and both were shipped here:
    /// `UIColor(someSwiftUIColor).resolvedColor(with:)` flattens to the current
    /// traits *at conversion*, so it resolves something already static and
    /// hands back the light value however dark you ask; and wrapping that
    /// conversion in `performAsCurrent` does not reach the SwiftUI bridge
    /// either. Every assertion here that claimed to check both appearances was
    /// checking light twice, which is exactly as good as not checking.
    private func rgb(_ color: Color,
                     _ style: UIUserInterfaceStyle = .light) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        var env = EnvironmentValues()
        env.colorScheme = style == .dark ? .dark : .light
        let c = color.resolve(in: env)
        return (CGFloat(c.red), CGFloat(c.green), CGFloat(c.blue))
    }

    /// Hue in degrees, which is what "these two look like the same colour"
    /// mostly comes down to across a set of pastels at one lightness.
    private func hue(_ color: Color, _ style: UIUserInterfaceStyle = .light) -> CGFloat {
        let c = rgb(color, style)
        let maxV = max(c.r, c.g, c.b), minV = min(c.r, c.g, c.b)
        let d = maxV - minV
        guard d > 0 else { return 0 }
        let h: CGFloat
        switch maxV {
        case c.r: h = 60 * (((c.g - c.b) / d).truncatingRemainder(dividingBy: 6))
        case c.g: h = 60 * (((c.b - c.r) / d) + 2)
        default:  h = 60 * (((c.r - c.g) / d) + 4)
        }
        return h < 0 ? h + 360 : h
    }

    private func separation(_ a: Color, _ b: Color,
                            _ style: UIUserInterfaceStyle = .light) -> CGFloat {
        let d = abs(hue(a, style) - hue(b, style))
        return min(d, 360 - d)
    }

    /// Nine tiles, nine different colours. The bug this replaces was two tiles
    /// sharing one.
    func testEveryTileHasItsOwnColour() {
        let swatches = OnboardingArt.tiles.map { rgb($0.fill) }
        for i in swatches.indices {
            for j in swatches.indices where j > i {
                let same = abs(swatches[i].r - swatches[j].r) < 0.004
                    && abs(swatches[i].g - swatches[j].g) < 0.004
                    && abs(swatches[i].b - swatches[j].b) < 0.004
                XCTAssertFalse(same, "tiles \(i) and \(j) are the same colour")
            }
        }
    }

    /// Two tiles that share an edge must not be from the same hue family.
    /// Diagonals are allowed — they touch only at a corner, so the eye does
    /// not read them as one block.
    func testNoTwoNeighbouringTilesShareAHueFamily() {
        // Orthogonal neighbours in the 3×3, by index.
        let edges = [(0,1),(1,2),(3,4),(4,5),(6,7),(7,8),
                     (0,3),(3,6),(1,4),(4,7),(2,5),(5,8)]
        for (a, b) in edges {
            let gap = separation(OnboardingArt.tiles[a].fill, OnboardingArt.tiles[b].fill)
            XCTAssertGreaterThan(gap, 25,
                                 "tiles \(a) and \(b) share an edge and are only "
                                 + "\(Int(gap))° apart in hue")
        }
    }

    /// The grid should not tip heavily warm or cool. It was five cool to four
    /// before the rebalance, which is fine; a 7–2 split would not be.
    func testTheGridIsRoughlyBalancedWarmToCool() {
        let warm = OnboardingArt.tiles.filter { t in
            let h = hue(t.fill)
            return h < 90 || h > 300
        }
        XCTAssertGreaterThanOrEqual(warm.count, 3, "the grid has gone cold")
        XCTAssertLessThanOrEqual(warm.count, 6, "the grid has gone hot")
    }

    // MARK: - The yellow runs through all three drawings

    /// The chosen app is yellow, its reflections are yellow, and its patterns
    /// are gold — one thread. Hue is what carries that, so the gold has to stay
    /// in the tiles' family in **both** appearances.
    func testTheGoldIsTheSameFamilyAsTheTileYellow() {
        let tile = OnboardingArt.Tint.yellow
        for style in [UIUserInterfaceStyle.light, .dark] {
            let gap = separation(OnboardingArt.gold, tile, style)
            XCTAssertLessThan(gap, 20,
                              "the gold has drifted \(Int(gap))° off the tile yellow in \(style)")
        }
    }

    /// And it has to stay clearly apart from the field dots it is scattered
    /// among, or the drawing loses its subject: which dots the lens caught.
    ///
    /// This is the constraint that made the night value a judgement rather than
    /// a lightening. The field is drawn in `chartPrimary`, which at night is
    /// bone — pale and barely saturated — so a gold lifted too far converges
    /// with it and the caught dots stop reading as caught.
    func testTheCaughtDotsStayApartFromTheFieldInBothAppearances() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let gold = rgb(OnboardingArt.gold, style)
            let field = rgb(Tokens.chartPrimary, style)
            let distance = sqrt(pow(gold.r - field.r, 2)
                                + pow(gold.g - field.g, 2)
                                + pow(gold.b - field.b, 2))
            XCTAssertGreaterThan(distance, 0.25,
                                 "gold and the field ink are too close in \(style)")
        }
    }

    /// Nine tiles, so the 3×3 has a middle for the mirror pane to sit on.
    func testTheGridHasNineTiles() {
        XCTAssertEqual(OnboardingArt.tiles.count, 9)
    }

    /// The gold exists twice: as this token and baked into `PatternGraph`'s
    /// two SVGs, which draw the lens and the caught dots. They are inches
    /// apart on one screen, and nothing but a `sed` in a comment keeps them
    /// equal.
    ///
    /// It no longer strokes the insight pill: that pill became a page 2 quote
    /// capsule and lost its outline, so nothing on the patterns page is gold
    /// except the asset. This test is now about the asset and the token alone.
    ///
    /// So: render the asset and look for the token's own colour in it. Change
    /// one without the other — the likely edit, since the token is what a
    /// developer finds first — and slide three shows a pill outlined in one
    /// gold beside a lens drawn in another. This has already paid for itself:
    /// warming the night gold (2026-08-16) is exactly that edit.
    func testTheGraphAssetUsesTheSameGoldAsTheToken() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let base = try XCTUnwrap(UIImage(named: "PatternGraph"))
            // `imageAsset.image(with:)` resolves the variant outright. Looking
            // the image up `compatibleWith:` still hands back something dynamic
            // that re-resolves at draw time, which silently drew the light
            // artwork for both passes.
            let image = base.imageAsset?.image(with: traits) ?? base
            let want = rgb(OnboardingArt.gold, style)

            // Drawn *inside* the trait collection. A dynamic image resolves
            // against whatever traits are current at draw time, not the ones it
            // was looked up with, so rendering outside this block quietly
            // produced the light artwork in both passes.
            let size = CGSize(width: 276, height: 144)
            var rendered = UIImage()
            traits.performAsCurrent {
                rendered = UIGraphicsImageRenderer(size: size).image { ctx in
                    UIColor.clear.setFill()
                    ctx.fill(CGRect(origin: .zero, size: size))
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
            }
            let cg = try XCTUnwrap(rendered.cgImage)
            var found = false
            var data = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            let context = CGContext(data: &data, width: cg.width, height: cg.height,
                                    bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            var nearest = CGFloat.greatestFiniteMagnitude
            for i in stride(from: 0, to: data.count, by: 4) where data[i + 3] > 200 {
                let d = abs(CGFloat(data[i]) / 255 - want.r)
                    + abs(CGFloat(data[i + 1]) / 255 - want.g)
                    + abs(CGFloat(data[i + 2]) / 255 - want.b)
                nearest = min(nearest, d)
                if d < 0.09 { found = true; break }
            }
            XCTAssertTrue(found,
                          "no pixel of the graph matches OnboardingArt.gold "
                          + "(\(want)) in \(style); nearest was \(nearest). "
                          + "The SVG and the token have drifted apart — "
                          + "regenerate pattern-graph-dark.svg.")
        }
    }

    /// Every glyph has to resolve, or the tile renders empty. These are
    /// authored names with no fallback, unlike the catalog's.
    func testEveryTileSymbolExists() {
        for tile in OnboardingArt.tiles {
            XCTAssertNotNil(UIImage(systemName: tile.symbol),
                            "\(tile.symbol) does not resolve and would render blank")
        }
    }
    #endif
}

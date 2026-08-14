import XCTest
import SwiftUI
@testable import AttentionMirror

/// The tile grid's colour rules (0072).
///
/// These guard a failure that has no symptom in code and none in a build: the
/// grid just looks muddy. It shipped once — `globe` and `gamecontroller` were
/// the same hex, because there were eight tints for nine tiles.
@MainActor
final class OnboardingArtTests: XCTestCase {

    #if canImport(UIKit)
    /// Resolved sRGB components for a tint, in the light appearance.
    private func rgb(_ color: Color) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let ui = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    /// Hue in degrees, which is what "these two look like the same colour"
    /// mostly comes down to across a set of pastels at one lightness.
    private func hue(_ color: Color) -> CGFloat {
        let c = rgb(color)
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

    private func separation(_ a: Color, _ b: Color) -> CGFloat {
        let d = abs(hue(a) - hue(b))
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

    /// The mirrored tile is the middle one — the drawing is about the mirror
    /// landing on it, and the badge is positioned against the centre.
    func testTheMirroredTileIsTheMiddleOfTheGrid() {
        XCTAssertEqual(OnboardingArt.mirroredTileIndex, 4)
        XCTAssertEqual(OnboardingArt.tiles.count, 9)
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

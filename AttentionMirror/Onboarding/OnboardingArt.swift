import SwiftUI

/// The onboarding illustrations' palette (0072).
///
/// The third and last place in the app allowed to name a colour literal, after
/// `Tokens` and `WrappedPalette` — and like `WrappedPalette` it lives beside
/// the feature that uses it rather than in `Tokens`, because these are
/// **illustration** colours. They mean "a pretend app tile", not "a raised
/// surface"; folding them into the semantic palette would invite a real screen
/// to reach for one.
///
/// Everything structural in these screens uses the real tokens, and the
/// mockups were drawn on them: the ground is `paper50`, the ink is `ink900`,
/// every disc and monogram chip is `sand200`, and the quote bubbles are
/// `surfaceRaised`. Only what is listed here is new.
///
/// ## The night values, and the one rule they follow
///
/// The mockups are light-only, so each value below needed a night answer.
/// **The tiles keep their pastels in both appearances**, and their glyphs are
/// always `Tokens.onChip` — dark ink — exactly as the sand chip does (0060
/// phase 5: sand does not darken, so a chip reads as a lit object on the dark
/// ground rather than a shadow of itself). These tiles are the same kind of
/// object as that chip, and the illustration is *of app icons*, which are lit
/// objects on a real home screen at night too.
///
/// The surfaces behind and around them do darken, because they are surfaces:
/// the mirror disc, the insight pill, and the ghost pill each carry a pair.
/// So does the gold, for a different reason — it has to stay recognisably the
/// tile yellow in both appearances, which is a matter of lightness rather than
/// hue. See `gold`.
enum OnboardingArt {

    // MARK: The nine tiles
    //
    // Sampled from the mockups. The order is the reading order of the 3x3
    // grid, and pages 1 and 4 draw the same nine so the last page reads as a
    // callback to the first.

    /// One pretend app on the home-screen grid: a pastel tile and an outline
    /// glyph. Not a real app — deliberately generic, so nobody reads the
    /// illustration as a claim about which apps we support.
    struct Tile: Identifiable {
        let id: Int
        let symbol: String
        let fill: Color
    }

    /// The tile pastels, named so they can be referred to rather than
    /// re-typed. Each is pinned across appearances for the reason above, so
    /// anything wearing one puts `Tokens.onChip` on it, never `textPrimary`.
    /// Nine tints for nine tiles — one each, no repeats.
    ///
    /// It was eight, which is why `globe` and `gamecontroller` were the same
    /// hex and the grid read as having three blues (Ananta, 2026-08-14).
    /// `blush` is the addition.
    ///
    /// Two families sit close enough to be worth knowing about when
    /// rearranging: `sky`/`blue` are 7° apart in hue, and `clay`/`yellow`/
    /// `amber` are all within 10°. A tile from either family must not end up
    /// **orthogonally adjacent** to another from the same one — diagonals are
    /// fine, since the tiles do not share an edge there. `OnboardingArtTests`
    /// checks it, because the failure is a grid that quietly looks muddy
    /// rather than anything that breaks.
    enum Tint {
        static let lavender = Color(light: 0xE2DCEC, dark: 0xE2DCEC)
        static let rose     = Color(light: 0xF0D9D5, dark: 0xF0D9D5)
        static let blush    = Color(light: 0xEFD9E6, dark: 0xEFD9E6)
        static let sky      = Color(light: 0xE2E8EF, dark: 0xE2E8EF)
        static let blue     = Color(light: 0xD8E4EC, dark: 0xD8E4EC)
        static let clay     = Color(light: 0xE5DDD0, dark: 0xE5DDD0)
        static let yellow   = Color(light: 0xF3E7C4, dark: 0xF3E7C4)
        static let green    = Color(light: 0xDBE4D6, dark: 0xDBE4D6)
        static let amber    = Color(light: 0xE3D8B9, dark: 0xE3D8B9)
    }

    /// Reading order, so index 4 is the middle of the 3×3 — which is the tile
    /// the mirror lands on, and the one the whole page is about.
    static let tiles: [Tile] = [
        // Camera and play swapped seats so the camera gets the neutral beige
        // back (Ananta, 2026-08-14). It could not simply take clay where it
        // was: the middle-right cell touches the centre, the centre is chat's
        // yellow, and clay is 9° from yellow. Clay's seats are the corners,
        // and the camera moved to one rather than the tint moving to it — an
        // icon swap leaves every adjacency already proven below untouched.
        Tile(id: 0, symbol: "camera",      fill: Tint.clay),
        // The heart keeps a pink, and takes the pinker one (Ananta). Rose here
        // does not work: it is 21° from clay, and clay's only seats are the
        // corners — everything else touches yellow or amber — so a rose heart
        // in the top middle leaves clay with nowhere to sit that is not beside
        // a colour it looks like.
        Tile(id: 1, symbol: "heart",       fill: Tint.blush),
        Tile(id: 2, symbol: "music.note",  fill: Tint.sky),
        Tile(id: 3, symbol: "globe",       fill: Tint.blue),
        // The mirrored tile: chat, in the yellow (Ananta, 2026-08-14). It is
        // the same yellow the quote capsules on the next page wear, which
        // makes the two drawings rhyme — this is the app the mirror is on,
        // those are the words it caught.
        Tile(id: 4, symbol: "bubble.left", fill: Tint.yellow),
        Tile(id: 5, symbol: "play.circle", fill: Tint.rose),
        Tile(id: 6, symbol: "cart",        fill: Tint.green),
        Tile(id: 7, symbol: "gamecontroller", fill: Tint.lavender),
        Tile(id: 8, symbol: "sun.max",     fill: Tint.amber),
    ]

    // A `mirroredTileIndex` lived here. Nothing read it once the permanent
    // outline came off the chosen tile: the mirror pane is centred over the
    // grid, and the middle of a 3x3 is the middle whatever a constant claims.
    // Left in place it would have described the drawing without steering it.

    // MARK: Marks

    /// The pattern-finding gold: the lens, the dots it catches, the insight
    /// pill's stroke.
    ///
    /// **It is the tile yellow, carried through.** The chosen app is yellow on
    /// the opening page, its reflections are yellow capsules on the next, and
    /// these are its patterns — one thread across three drawings (Ananta,
    /// 2026-08-14). The hue is already the tiles' 45°; what has to change per
    /// appearance is *lightness*, and that is why this is no longer pinned.
    ///
    /// By day the tiles' 86% lightness would vanish on paper, so the mark is
    /// a saturated 47%. At night that same 47% is a muddy smear on an 8%
    /// ground while everything it echoes is pale — so the night value lifts
    /// toward the tiles, and stops short of them at 77%.
    ///
    /// Short of them, not at them, because of what else is on that page: the
    /// field dots are drawn in bone (94%, barely saturated), and if the caught
    /// dots converge with the field the drawing stops having a subject. Butter
    /// itself scores 0.15 against bone, well under the 0.25 the test demands;
    /// this scores 0.33. That gap is the whole design of the night value, and
    /// it is why the answer to "make it warmer" is a few points rather than a
    /// match. It was 70% and read as a separate, harder yellow beside the
    /// butter on the pages before it (Ananta, 2026-08-16).
    ///
    /// Worth knowing this is a **new hue** in a palette that had none. 0069
    /// removed the app's stray system-blue accent on the grounds that a
    /// designed screen should not stand beside a stock one. This does not
    /// reopen that: it is an illustration colour, scoped to two drawings, and
    /// no control anywhere is allowed to tint itself with it.
    static let gold = Color(light: 0xC9A227, dark: 0xEDD79A)

    // MARK: Surfaces

    /// The insight pill on the patterns page. Pale yellow by day; by night the
    /// plain raised-card tone, so it separates from the ground the way a card
    /// does. Its text is `Tokens.textPrimary` and inverts with everything else.
    ///
    /// The night value was `0x2A2418`, an amber-tinted dark, and the tint was
    /// leaking: at 27% saturation it is a brown plate, and the gold outline
    /// antialiases into it from both sides, so the line's edge pixels blend
    /// brown and the whole outline reads orange beside the caught dots it is
    /// supposed to match (Ananta, 2026-08-16). `0x211F1C` is `Tokens`' own
    /// `night800` — deliberately the same value, not a coincidence: at night
    /// this is simply a card, and the warmth on this page belongs to the gold.
    /// A fill that competes for it makes the one mark that matters look wrong.
    ///
    /// This was briefly filled with the quote capsules' butter, to tie the
    /// pages together by making it the same object as a quote. It tied them and
    /// it was too loud (Ananta, 2026-08-16): a solid butter block under the
    /// drawing takes the page, and the pill is a caption, not the subject. The
    /// tie belongs in the gold instead, where it is a shift in tone rather than
    /// a slab — see `gold`. Keep this one a surface.
    static let insightFill = Color(light: 0xFDF6E3, dark: 0x211F1C)

    /// The big disc the grid sits inside on the closing page — the mirror
    /// itself. A paler sand than the chip by day; by night the raised tone,
    /// warmed, since a sand-bright disc at that size would be a lamp.
    static let mirrorDisc = Color(light: 0xF4F1E9, dark: 0x262320)

    /// The thought being cast off ("doomscroll"). Deliberately greyer and
    /// flatter than the quote bubbles on page 2, which are white and present:
    /// this one is leaving.
    static let ghostFill = Color(light: 0xF1F0EE, dark: 0x232120)

    // A `discShadow` lived here for the mirror mark on the opening page, and
    // went with it (2026-08-14). If whatever replaces the mark needs lift, the
    // finding worth keeping is that it has to be **tight**: at radius 10 and
    // 0.16 opacity it read as grey haze around the disc rather than as
    // anything lifted, and the mockup's own bubbles darken by only about 3%
    // over 4pt. Zero at night either way — 0060's rule that shadows in the
    // dark read as grime.

    /// The light that sweeps across the **opening page's pane**, and only that
    /// one. White in both appearances: the tiles it crosses keep their pastels
    /// at night, so a sheen that inverted would be a dark smear on a light
    /// tile.
    ///
    /// 0.7, flat across a solid band — the sheen as designed. It was briefly
    /// 0.85, to compensate for a gradient falloff that page should never have
    /// had. The closing page's disc wears the same *drawing* and none of these
    /// numbers: its colour is `discGlint`, its band is feathered, and its clock
    /// is `OnboardingMotion.discSheen`. They are two mirrors, not one value
    /// shared.
    static let sheen = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                             lightOpacity: 0.7, darkOpacity: 0.7)

    /// The same light on the closing page's disc, at a fraction of the pane's
    /// strength in both appearances. Peaks, like `sheen`, not flat values.
    ///
    /// At night the pane's number was aggressive (Ananta, 2026-08-16), and the
    /// reason is what is underneath. The pane has no fill — it crosses pastel
    /// tiles, and those keep their pastels in both appearances, so 85% white
    /// lands on a mid-tone either way. The disc is a **fill**, and it darkens:
    /// by day that white on near-white sand is barely a change, by night it is
    /// a bar on a near-black plate. Same number, opposite results.
    ///
    /// By day the fault was the opposite one — not brightness but *legibility
    /// as an event*. The disc is near-white, so nothing happened on the sand;
    /// what the eye caught was the pastel tiles inside it brightening, which
    /// reads as the drawing animating rather than the surface being glossy.
    /// The answer is the same in both: a wide band nobody can track. Wide
    /// enough and slow enough, a sweep stops being something you watch and
    /// becomes something you assume about the material.
    ///
    /// **Width and speed carry that, not faintness.** These were 0.28 and 0.20
    /// and the light had disappeared (Ananta, 2026-08-16) — a peak that low,
    /// spread over 70% of the span and then blurred again on top, is nothing
    /// anywhere. Gloss you cannot see is not subtle, it is absent. The peak
    /// pays for the spreading; `MirrorSheen.blur` stopped charging twice for
    /// it.
    static let discGlint = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                                 lightOpacity: 0.55, darkOpacity: 0.34)

    /// The arcs a voice leaves behind the mic disc.
    ///
    /// Quieter than `Tokens.chip`, which is what they were first drawn in.
    /// Sand deliberately does not darken (0060 phase 5), which is right for a
    /// disc — a lit object — and wrong for a hairline: at full strength on the
    /// night ground the arcs read as bright wires cutting across the quote
    /// above them rather than as sound leaving the disc.
    static let arc = Color(light: 0xECE5D8, dark: 0x4A443A)

    // MARK: Art type
    //
    // The illustrations' text is pinned to fixed sizes, exactly as the tile
    // glyphs are: it is *drawing*, not reading matter. Left on the Dynamic
    // Type scale it outgrows the boxes these compositions are built from and
    // the quotes truncate mid-word — which is what shipped. Large type is
    // served by the carousel's accessibility fallback, which replaces these
    // drawings with their labels rather than trying to reflow them.

    /// An overheard reason, in a quote bubble.
    static let quoteFont = Font.system(size: 17, design: .rounded)
    /// The insight pill, and the ghost pill.
    static let pillFont = Font.system(size: 12, design: .rounded).weight(.semibold)
}

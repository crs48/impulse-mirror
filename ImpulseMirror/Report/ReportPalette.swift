import SwiftUI

/// The study report's palette (0083 WP7), ported from the design boards
/// (docs/design/weekly-report-study, boards 1c/3a). A sanctioned colour
/// file in the `WrappedPalette` tradition — named in `Tokens.swift`'s
/// exemption list — because the report is the study's document surface and
/// carries the boards' own hues: the gold accent, the verdict pair, and the
/// per-thread pastels.
///
/// Two registers on purpose:
///
/// - **In-page colours are light/dark pairs** (`Color(light:dark:)`), so the
///   report holds in both appearances like the rest of the app. Fills that
///   are pale tints by day become the same hue at low opacity by night,
///   which keeps meaning without shipping a second palette.
/// - **The share card is pinned dark** (`CardInk`), exactly like the wrapped
///   costume: it is a share PNG first, and must render identically whatever
///   appearance the device is in. White-ish text on near-black, gold accent,
///   never accent-on-accent (project memory: the glass trap).
enum ReportPalette {

    // MARK: Accent (the boards' gold)

    /// Kicker text and highlighted labels. Darker by day for contrast on
    /// paper, brighter by night.
    static let accent = Color(light: 0xB3922F, dark: 0xD9B13B)
    /// Highlighted chart bars — the outlier day, the peak band.
    static let accentBar = Color(light: 0xD9B13B, dark: 0xD9B13B)
    /// The intention card's gold-washed ground and its inset border.
    static let intentionGround = Color(light: 0xFDF3D3, dark: 0xD9B13B,
                                       darkOpacity: 0.14)
    static let intentionBorder = Color(light: 0xD9B13B, dark: 0xD9B13B)

    // MARK: Verdicts (More / Same / Less)

    static let moreText = Color(light: 0x61805A, dark: 0xA9C49C)
    static let moreFill = Color(light: 0xEDF3E9, dark: 0xA9C49C, darkOpacity: 0.18)
    static let lessText = Color(light: 0xB0705F, dark: 0xDBA99E)
    static let lessFill = Color(light: 0xF7ECE9, dark: 0xDBA99E, darkOpacity: 0.18)
    static let sameText = Color(light: 0x3C3C43, dark: 0xEBE6DA,
                                lightOpacity: 0.55, darkOpacity: 0.60)
    static let sameFill = Color(light: 0x3C3C43, dark: 0xEBE6DA,
                                lightOpacity: 0.07, darkOpacity: 0.10)

    /// The sort-summary bar's three segments (board 3a "01").
    static let segmentMore = Color(light: 0xA9C49C, dark: 0xA9C49C, darkOpacity: 0.75)
    static let segmentSame = Color(light: 0xE0DCD2, dark: 0xEBE6DA, darkOpacity: 0.30)
    static let segmentLess = Color(light: 0xDBA99E, dark: 0xDBA99E, darkOpacity: 0.75)

    // MARK: Threads

    /// The per-thread pastels, assigned by row order like the boards.
    /// At night the same hues drop to a tint so the bars stay quiet.
    static let threadTints: [Color] = [
        Color(light: 0xF0E0A8, dark: 0xF0E0A8, darkOpacity: 0.45),
        Color(light: 0xE6DEF2, dark: 0xE6DEF2, darkOpacity: 0.45),
        Color(light: 0xF2D7D2, dark: 0xF2D7D2, darkOpacity: 0.45),
        Color(light: 0xDBE6F3, dark: 0xDBE6F3, darkOpacity: 0.45),
        Color(light: 0xDFE9DA, dark: 0xDFE9DA, darkOpacity: 0.45),
        Color(light: 0xE7E3DA, dark: 0xE7E3DA, darkOpacity: 0.45),
    ]

    static func threadTint(_ index: Int) -> Color {
        threadTints[((index % threadTints.count) + threadTints.count) % threadTints.count]
    }

    /// A bar's empty track, and the ground behind chart baselines.
    static let track = Color(light: 0x3C3C43, dark: 0xEBE6DA,
                             lightOpacity: 0.06, darkOpacity: 0.10)

    // MARK: Quotes

    /// The quote chip's warm ground (board 1c "04").
    static let quoteGround = Color(light: 0xF7F3EA, dark: 0xEBE6DA,
                                   darkOpacity: 0.08)

    // MARK: The share card (pinned dark, like the wrapped costume)

    enum CardInk {
        static let ground = Color(red: 0.114, green: 0.114, blue: 0.122)   // #1D1D1F
        static let text = Color(red: 0.980, green: 0.976, blue: 0.961)     // #FAF9F5
        static let textDim = text.opacity(0.60)
        static let textFaint = text.opacity(0.45)
        static let gold = Color(red: 0.851, green: 0.694, blue: 0.231)     // #D9B13B
        static let rule = text.opacity(0.14)
        // The ring art's constellation dots (#A9C49C, #DBA99E).
        static let dotGreen = Color(red: 0.663, green: 0.769, blue: 0.612)
        static let dotClay = Color(red: 0.859, green: 0.663, blue: 0.620)
    }
}

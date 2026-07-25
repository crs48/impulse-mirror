import SwiftUI

/// One renderable wrapped card (0045): a manifest entry joined with its copy,
/// plus the digest context the face needs (histogram for the clock, app row
/// for the stat card). Built by WrappedReviewView from a CardDeck.
struct ResolvedCard: Identifiable, Equatable {
    let entry: CardManifestEntry
    let copy: CardCopy
    let archetype: Archetype
    let digest: WeeklyDigest

    var id: String { entry.kind.rawValue }
    var kind: CardKind { entry.kind }
}

/// The review's once-a-week costume moment (0045): the app stays neutral and
/// grayscale everywhere else; these six gradients live only here. Cards are
/// dark art with white or near-white text — never text tinted with the
/// surface's own hue (the accent-on-accent rule, generalized).
enum WrappedPalette {
    static func gradient(for kind: CardKind) -> LinearGradient {
        LinearGradient(colors: colors(for: kind),
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func colors(for kind: CardKind) -> [Color] {
        switch kind {
        case .essay:       // midnight
            [Color(red: 0.10, green: 0.11, blue: 0.28), Color(red: 0.02, green: 0.02, blue: 0.10)]
        case .topApp:      // dusk purple
            [Color(red: 0.38, green: 0.15, blue: 0.50), Color(red: 0.13, green: 0.05, blue: 0.28)]
        case .clock:       // deep teal
            [Color(red: 0.04, green: 0.32, blue: 0.36), Color(red: 0.01, green: 0.11, blue: 0.16)]
        case .ownWords:    // plum
            [Color(red: 0.42, green: 0.10, blue: 0.28), Color(red: 0.15, green: 0.03, blue: 0.12)]
        case .walkedAway:  // moss
            [Color(red: 0.13, green: 0.34, blue: 0.20), Color(red: 0.03, green: 0.12, blue: 0.08)]
        case .archetype:   // ember
            [Color(red: 0.55, green: 0.20, blue: 0.08), Color(red: 0.20, green: 0.05, blue: 0.04)]
        }
    }
}

/// One full-bleed card face. Everything on the card is part of the shareable
/// artifact — branding and week label included, so a raw screenshot is
/// self-attributing. Controls (share, close) live OUTSIDE this view.
/// Type is pinned to `.large` like most wrapped-style surfaces; the carousel
/// offers a plain scrolling fallback at accessibility sizes.
struct WrappedCardFace: View {
    let card: ResolvedCard
    /// Corner radius 0 for the rendered share export (the PNG is the card).
    var corner: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title.uppercased())
                .font(.system(.footnote, design: .rounded).weight(.bold))
                .tracking(1.5)
                .opacity(0.75)
            content
            Spacer(minLength: 0)
            footer
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(WrappedPalette.gradient(for: card.kind))
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .combine)
    }

    /// The archetype card leads with the label itself; the model's title (if
    /// different) would just compete with it.
    private var title: String {
        card.kind == .archetype ? "Your archetype" : card.copy.title
    }

    @ViewBuilder private var content: some View {
        switch card.kind {
        case .essay:
            // 0048 — the line protocol: a lede row plus "- " bullet rows.
            // Captions without bullet lines (stored v8-era decks, the
            // paragraph arm) parse as one lede and render as before.
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(EssayLines.parse(card.copy.caption).enumerated()),
                        id: \.offset) { _, line in
                    switch line {
                    case .lede(let text):
                        Text(emphasizingNumbers(text))
                            .font(.system(.body, design: .rounded).weight(.medium))
                            .lineSpacing(4)
                    case .bullet(let text):
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text("\u{2022}")
                                .font(.system(.callout, design: .rounded))
                                .opacity(0.55)
                            Text(emphasizingNumbers(text))
                                .font(.system(.callout, design: .rounded))
                                .lineSpacing(3)
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        case .topApp:
            VStack(alignment: .leading, spacing: 10) {
                if let app = card.entry.app {
                    Label(app, systemImage: appSymbol(app))
                        .font(.system(.title2, design: .rounded).weight(.bold))
                }
                bigNumber(card.entry.numbers.first ?? 0, unit: "reaches")
                caption
            }
        case .clock:
            VStack(alignment: .leading, spacing: 10) {
                if let hour = card.entry.peakHour {
                    RadialClockView(histogram: card.digest.hourHistogram, peakHour: hour)
                        .frame(maxWidth: .infinity)
                        .frame(height: 190)
                }
                caption
            }
        case .ownWords:
            VStack(alignment: .leading, spacing: 10) {
                Text("\u{201C}")
                    .font(.system(size: 72, weight: .black, design: .serif))
                    .opacity(0.4)
                    .frame(height: 44, alignment: .top)
                Text(card.copy.caption)
                    .font(.system(.title3, design: .serif).weight(.medium))
                    .italic()
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .walkedAway:
            VStack(alignment: .leading, spacing: 10) {
                bigNumber(card.entry.numbers.first ?? 0, unit: "times you walked away")
                caption
            }
        case .archetype:
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: card.archetype.symbol)
                    .font(.system(size: 56, weight: .semibold))
                    .opacity(0.9)
                Text(card.archetype.rawValue)
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                caption
            }
        }
    }

    private var caption: some View {
        Text(emphasizingNumbers(card.copy.caption))
            .font(.system(.callout, design: .rounded))
            .lineSpacing(3)
            .opacity(0.9)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func bigNumber(_ n: Int, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)")
                .font(.system(size: 88, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
            Text(unit)
                .font(.system(.headline, design: .rounded))
                .opacity(0.8)
        }
    }

    /// Same lookup the lab's AppChip uses: known apps get their symbol,
    /// anything else a generic tile.
    private func appSymbol(_ name: String) -> String {
        SchemeRegistry.known
            .first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?
            .symbol ?? "square.grid.2x2"
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("ATTENTION MIRROR")
                .font(.system(.caption2, design: .rounded).weight(.bold))
                .tracking(1.2)
            Spacer()
            Text(weekLabel)
                .font(.system(.caption2, design: .rounded))
        }
        .opacity(0.6)
    }

    private var weekLabel: String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: card.digest.weekEnding) else {
            return card.digest.weekEnding
        }
        return "Week ending \(date.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

/// The week as a 24-spoke clock: one spoke per hour, length from the
/// histogram, the peak hour lit. Midnight at the top, noon at the bottom,
/// like a clock face that runs the whole day.
struct RadialClockView: View {
    let histogram: [Int]
    let peakHour: Int

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let inner = side * 0.26
            let maxLen = side * 0.20
            let peak = max(histogram.max() ?? 1, 1)
            ZStack {
                ForEach(0..<24, id: \.self) { hour in
                    let value = hour < histogram.count ? histogram[hour] : 0
                    let length = 4 + maxLen * CGFloat(value) / CGFloat(peak)
                    Capsule()
                        .fill(hour == peakHour ? Color.white : Color.white.opacity(0.32))
                        .frame(width: hour == peakHour ? 5 : 3.5, height: length)
                        .offset(y: -(inner + length / 2))
                        .rotationEffect(.degrees(Double(hour) / 24 * 360))
                }
                Text(peakHour.twelveHourLabel)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityLabel("Reaches peak around \(peakHour.twelveHourLabel)")
    }
}

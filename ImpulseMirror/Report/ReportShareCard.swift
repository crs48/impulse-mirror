import SwiftUI

/// The report's share card (board 1c "08", amended by gates D2/D3): the
/// title is the USER'S picked quote — never a generated persona name — the
/// stat chips carry skip rate in the old turn-backs slot, and the footer
/// mark says IMPULSE MIRROR. Pinned dark like the wrapped costume, because
/// it is a share PNG first (`ReportPalette.CardInk`).
///
/// The design board breathes its ring (`am-breathe`); this one is still on
/// purpose — `Motion` rules out ambient looping animation, and a share
/// artifact should look exactly like its export.
struct ReportShareCardBlock: View {
    let section: ReportSectionModel
    let stats: [ReportShareStat]

    private var titleBlock: StudyReport.Block? {
        section.blocks.first { $0.templateID == "share_card.title" }
    }

    private var subtitleBlock: StudyReport.Block? {
        section.blocks.first { $0.templateID == "share_card.subtitle" }
    }

    var body: some View {
        VStack(spacing: 0) {
            ReportShareCardArt()
                .padding(.top, 6)
            if let kicker = section.kicker {
                Text(kicker)
                    .font(.amCaption.weight(.bold))
                    .kerning(1.4)
                    .foregroundStyle(ReportPalette.CardInk.textFaint)
                    .multilineTextAlignment(.center)
                    .padding(.top, 18)
            }
            if let titleBlock {
                Text(titleBlock.text)
                    .font(.amHeadline)
                    .foregroundStyle(ReportPalette.CardInk.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Tokens.Space.s)
            }
            if let subtitleBlock {
                Text(subtitleBlock.text)
                    .font(.amCaption)
                    .foregroundStyle(ReportPalette.CardInk.textDim)
                    .multilineTextAlignment(.center)
                    .padding(.top, Tokens.Space.s)
            }
            statRow
                .padding(.top, Tokens.Space.m + 2)
            Text(ReportChrome.markLine)
                .font(.amCaption.weight(.medium))
                .kerning(1.0)
                .foregroundStyle(ReportPalette.CardInk.textFaint)
                .padding(.top, Tokens.Space.m)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 22)
        .background(
            RoundedRectangle(cornerRadius: Tokens.cardRadius + 4, style: .continuous)
                .fill(ReportPalette.CardInk.ground)
        )
        // The card is its own dark world in either appearance; its text
        // styles must resolve against it, not the surrounding scheme.
        .environment(\.colorScheme, .dark)
    }

    private var statRow: some View {
        VStack(spacing: Tokens.Space.m - 4) {
            Rectangle()
                .fill(ReportPalette.CardInk.rule)
                .frame(height: 1)
            // Adaptive: four across at standard type, wrapping at larger
            // sizes so the chips never truncate.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: Tokens.Space.m - 4)],
                      spacing: Tokens.Space.m - 4) {
                ForEach(stats) { stat in
                    VStack(spacing: 2) {
                        Text(stat.value)
                            .font(.amBody.weight(.bold))
                            .foregroundStyle(stat.accented
                                             ? ReportPalette.CardInk.gold
                                             : ReportPalette.CardInk.text)
                        Text(stat.label)
                            .font(.amCaption)
                            .foregroundStyle(ReportPalette.CardInk.textFaint)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// The card's decorative ring-and-dots mark, still (see the file comment).
struct ReportShareCardArt: View {
    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.13, to: 1.0)
                .stroke(ReportPalette.CardInk.gold, lineWidth: 2)
                .rotationEffect(.degrees(-30))
            dot(x: -18, y: -12, size: 7, color: ReportPalette.CardInk.gold)
            dot(x: 0, y: -22, size: 6, color: ReportPalette.CardInk.gold)
            dot(x: 10, y: 0, size: 8, color: ReportPalette.CardInk.dotGreen)
            dot(x: -10, y: 8, size: 5, color: ReportPalette.CardInk.dotClay)
            dot(x: 2, y: 16, size: 6, color: ReportPalette.CardInk.text)
        }
        .frame(width: 84, height: 84)
        .accessibilityHidden(true)
    }

    private func dot(x: CGFloat, y: CGFloat, size: CGFloat, color: Color) -> some View {
        Circle().fill(color).frame(width: size, height: size).offset(x: x, y: y)
    }
}

/// The export layout: the same card at the fixed 9:16 story geometry the
/// share artifact uses (360x640 points, rendered @3x to 1080x1920) — the
/// wrapped card export's convention, outliving the deck (0080 swap).
struct ReportShareCardExportView: View {
    let section: ReportSectionModel
    let stats: [ReportShareStat]

    var body: some View {
        ZStack {
            ReportPalette.CardInk.ground
            ReportShareCardBlock(section: section, stats: stats)
                .padding(Tokens.Space.l)
        }
        .frame(width: 360, height: 640)
    }
}

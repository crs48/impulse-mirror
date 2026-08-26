import SwiftUI

/// The report's blocks (0083 WP7): one self-contained view per design block
/// (boards 1c/3a), each renderable on screen and in a share export. Text
/// comes from the section's document blocks verbatim; charts read the typed
/// payloads `StudyReportModel` decoded. Nothing here computes a metric.

// MARK: - Shared chrome

/// Layout constants shared by the blocks. Kept local to the report: they
/// are the boards' own measurements, not app-wide tokens.
enum ReportLayout {
    static let cardPadding: CGFloat = 20
    static let cardSpacing: CGFloat = 14
    static let innerRadius: CGFloat = 18
    static let dayChartHeight: CGFloat = 86
    static let hourChartHeight: CGFloat = 84
    /// The export image's page width, board geometry.
    static let exportWidth: CGFloat = 402
}

/// Is this view rendering for a share image? Exports hide interactive
/// chrome (share buttons, disclosure controls) and flatten the record.
private struct ReportExportModeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var reportExportMode: Bool {
        get { self[ReportExportModeKey.self] }
        set { self[ReportExportModeKey.self] = newValue }
    }
}

/// One raised card with the section kicker row and an optional per-block
/// share affordance (the whole-report share lives on the cover).
struct ReportSectionCard<Content: View>: View {
    let kicker: String?
    var onShare: (() -> Void)?
    @ViewBuilder var content: () -> Content

    @Environment(\.reportExportMode) private var exporting

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                if kicker != nil || (onShare != nil && !exporting) {
                    HStack(alignment: .firstTextBaseline) {
                        if let kicker {
                            Text(kicker)
                                .font(.amCaption.weight(.bold))
                                .kerning(1.1)
                                .foregroundStyle(Tokens.textTertiary)
                        }
                        Spacer(minLength: 0)
                        if let onShare, !exporting {
                            ReportShareButton(action: onShare)
                        }
                    }
                }
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(ReportLayout.cardPadding)
        }
    }
}

/// The quiet per-block share affordance.
struct ReportShareButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "square.and.arrow.up")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textTertiary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Share this block")
    }
}

/// A document block's sentence, styled by its role. Headline blocks get
/// display prominence; chrome blocks read as captions; stat blocks are body
/// prose.
struct ReportBlockText: View {
    let block: StudyReport.Block
    var role: Role = .auto

    enum Role { case auto, headline, body, caption }

    var body: some View {
        Text(block.text)
            .font(font)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var resolvedRole: Role {
        guard case .auto = role else { return role }
        if block.templateID.hasSuffix(".headline") { return .headline }
        if block.kind == .chrome { return .caption }
        return .body
    }

    private var font: Font {
        switch resolvedRole {
        case .headline: return .amHeadline
        case .caption: return .amCaption
        default: return .amBody
        }
    }

    private var color: Color {
        switch resolvedRole {
        case .headline: return Tokens.textPrimary
        case .caption: return Tokens.textSecondary
        default: return Tokens.textPrimary
        }
    }
}

// MARK: - Cover (board 1c "Cover")

struct ReportCoverBlock: View {
    let model: StudyReportModel
    let section: ReportSectionModel
    var onShare: (() -> Void)?

    @Environment(\.reportExportMode) private var exporting

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(ReportChrome.coverKicker)
                    .font(.amCaption.weight(.bold))
                    .kerning(1.4)
                    .foregroundStyle(ReportPalette.accent)
                Spacer(minLength: 0)
                if let onShare, !exporting {
                    Button(ReportChrome.share, action: onShare)
                        .font(.amAction)
                        .foregroundStyle(Tokens.textSecondary)
                        .buttonStyle(.plain)
                        .accessibilityLabel("Share the whole report")
                }
            }
            (Text(ReportChrome.coverTitle(weekIndex: model.weekIndex))
                + Text(verbatim: "\n")
                + Text(model.appName))
                .font(.amDisplay)
                .foregroundStyle(Tokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(ReportChrome.coverDateLine(model.dateRange))
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .padding(.top, Tokens.Space.xs)
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block,
                                role: block.kind == .chrome ? .body : .auto)
                    .padding(.top, Tokens.Space.s)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Sort summary (board 3a "01")

struct ReportSortSummaryBlock: View {
    let section: ReportSectionModel
    let more: Int
    let same: Int
    let less: Int

    private var total: Int { max(more + same + less, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            if let headline = section.headlineBlock {
                ReportBlockText(block: headline)
            }
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ReportPalette.segmentMore
                        .frame(width: geo.size.width * CGFloat(more) / CGFloat(total))
                    ReportPalette.segmentSame
                        .frame(width: geo.size.width * CGFloat(same) / CGFloat(total))
                    ReportPalette.segmentLess
                }
            }
            .frame(height: 26)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
            HStack(alignment: .top) {
                tally(ReportChrome.verdictMore, more, ReportPalette.moreText,
                      alignment: .leading)
                Spacer(minLength: Tokens.Space.s)
                tally(ReportChrome.verdictSame, same, ReportPalette.sameText,
                      alignment: .center)
                Spacer(minLength: Tokens.Space.s)
                tally(ReportChrome.verdictLess, less, ReportPalette.lessText,
                      alignment: .trailing)
            }
            ForEach(Array(section.bodyBlocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block, role: .body)
            }
        }
    }

    private func tally(_ label: String, _ value: Int, _ color: Color,
                       alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(label)
                .font(.amCaption.weight(.bold))
                .kerning(0.8)
                .foregroundStyle(color)
            Text(String(value))
                .font(.amBody.weight(.bold))
                .foregroundStyle(Tokens.textPrimary)
        }
    }
}

// MARK: - The count (boards 1c "01" / 3a "02")

struct ReportCountsBlock: View {
    let section: ReportSectionModel
    let days: [ReportDay]

    private var total: Int { days.reduce(0) { $0 + $1.value } }
    private var maxValue: Int { max(days.map(\.value).max() ?? 1, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s) {
                Text(String(total))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .foregroundStyle(Tokens.textPrimary)
                Text(ReportChrome.reachesUnit)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
            }
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(days) { day in
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(day.isOutlier ? ReportPalette.accentBar
                                                : Tokens.chartPrimary.opacity(0.88))
                            .frame(height: barHeight(day.value))
                            .frame(maxHeight: ReportLayout.dayChartHeight,
                                   alignment: .bottom)
                        Text(day.label)
                            .font(.amCaption)
                            .fontWeight(day.isOutlier ? .bold : .regular)
                            .foregroundStyle(day.isOutlier ? ReportPalette.accent
                                                           : Tokens.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)   // the callout sentence carries the data
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block, role: .body)
            }
        }
    }

    private func barHeight(_ value: Int) -> CGFloat {
        max(ReportLayout.dayChartHeight * CGFloat(value) / CGFloat(maxValue), 3)
    }
}

// MARK: - The rhythm (board 1c "02")

struct ReportRhythmBlock: View {
    let section: ReportSectionModel
    let values: [Int]
    let highlighted: Set<Int>

    private var maxValue: Int { max(values.max() ?? 1, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(values.indices, id: \.self) { hour in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(highlighted.contains(hour)
                              ? ReportPalette.accentBar
                              : Tokens.chartPrimary.opacity(0.80))
                        .frame(height: barHeight(values[hour]))
                        .frame(maxWidth: .infinity,
                               maxHeight: ReportLayout.hourChartHeight,
                               alignment: .bottom)
                }
            }
            .accessibilityHidden(true)   // the band sentence carries the data
            HStack {
                ForEach(Array(ReportChrome.hourAxisLabels.enumerated()),
                        id: \.offset) { index, label in
                    if index > 0 { Spacer(minLength: 0) }
                    Text(label)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textTertiary)
                }
            }
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block, role: .body)
            }
        }
    }

    private func barHeight(_ value: Int) -> CGFloat {
        max(ReportLayout.hourChartHeight * CGFloat(value) / CGFloat(maxValue), 2)
    }
}

// MARK: - Threads (boards 1c "03" / 3a "03")

struct ReportThreadsBlock: View {
    let section: ReportSectionModel
    let threads: [ReportThread]

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            if let headline = section.headlineBlock {
                ReportBlockText(block: headline)
            }
            // Provenance caption sits under the headline, before the rows.
            ForEach(Array(chromeBlocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block, role: .caption)
            }
            VStack(alignment: .leading, spacing: Tokens.Space.m - 4) {
                ForEach(threads) { thread in
                    ReportThreadRow(thread: thread)
                }
            }
            ForEach(Array(statBodyBlocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block, role: .body)
            }
        }
    }

    private var chromeBlocks: [StudyReport.Block] {
        section.bodyBlocks.filter { $0.kind == .chrome }
    }

    private var statBodyBlocks: [StudyReport.Block] {
        section.bodyBlocks.filter { $0.kind == .stat }
    }
}

/// One thread: name + count, its bar, and the verdict tag when a sort
/// exists. The tag rides the name row and the name wraps, so the row holds
/// at accessibility type sizes.
struct ReportThreadRow: View {
    let thread: ReportThread

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s) {
                (Text(thread.label).font(.amBody.weight(.medium))
                    .foregroundStyle(Tokens.textPrimary)
                 + Text(verbatim: "  ")
                 + Text(ReportChrome.countTag(thread.count)).font(.amCaption)
                    .foregroundStyle(Tokens.textTertiary))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let verdict = thread.verdict {
                    ReportVerdictTag(verdict: verdict)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(ReportPalette.track)
                    Capsule().fill(ReportPalette.threadTint(thread.tintIndex))
                        .frame(width: max(geo.size.width * thread.fraction, 6))
                }
            }
            .frame(height: 9)
            .accessibilityHidden(true)
        }
    }
}

struct ReportVerdictTag: View {
    let verdict: ReportVerdict

    var body: some View {
        Text(verdict.tag)
            .font(.amCaption.weight(.bold))
            .kerning(0.6)
            .foregroundStyle(textColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(fillColor))
    }

    private var textColor: Color {
        switch verdict {
        case .more: return ReportPalette.moreText
        case .same: return ReportPalette.sameText
        case .less: return ReportPalette.lessText
        }
    }

    private var fillColor: Color {
        switch verdict {
        case .more: return ReportPalette.moreFill
        case .same: return ReportPalette.sameFill
        case .less: return ReportPalette.lessFill
        }
    }
}

// MARK: - Quotes (board 1c "04")

struct ReportQuotesBlock: View {
    let section: ReportSectionModel

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m - 4) {
            if let headline = section.headlineBlock {
                ReportBlockText(block: headline)
            }
            ForEach(section.chips, id: \.reflectionID) { chip in
                ReportQuoteChip(chip: chip)
            }
            ForEach(Array(section.bodyBlocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block, role: .caption)
            }
        }
    }
}

struct ReportQuoteChip: View {
    let chip: StudyReport.Chip

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            if let caption = chip.caption {
                Text(caption)
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
            Text(verbatim: "\u{201C}\(chip.text)\u{201D}")
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Tokens.Space.m)
        .background(
            RoundedRectangle(cornerRadius: ReportLayout.innerRadius, style: .continuous)
                .fill(ReportPalette.quoteGround)
        )
    }
}

// MARK: - Noticed (board 1c "06")

struct ReportAnomaliesBlock: View {
    let section: ReportSectionModel

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { index, block in
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.m - 4) {
                    Text(ReportChrome.roman(index + 1))
                        .font(.amCaption.weight(.bold))
                        .foregroundStyle(ReportPalette.accent)
                        .frame(minWidth: 16, alignment: .leading)
                    ReportBlockText(block: block, role: .body)
                }
            }
        }
    }
}

// MARK: - Doors (board 1c "07")

struct ReportDoorsBlock: View {
    let section: ReportSectionModel

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m - 4) {
            ForEach(Array(chromeBlocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block, role: .caption)
            }
            ForEach(Array(doorBlocks.enumerated()), id: \.offset) { _, block in
                ReportBlockText(block: block, role: .body)
                    .padding(Tokens.Space.m)
                    .background(
                        RoundedRectangle(cornerRadius: ReportLayout.innerRadius,
                                         style: .continuous)
                            .strokeBorder(Tokens.outline.opacity(0.5),
                                          lineWidth: Tokens.outlineWidth)
                    )
            }
        }
    }

    private var chromeBlocks: [StudyReport.Block] {
        section.blocks.filter { $0.kind == .chrome }
    }

    private var doorBlocks: [StudyReport.Block] {
        section.blocks.filter { $0.kind == .stat }
    }
}

// MARK: - Intention (board 1c "Next week")

struct ReportIntentionBlock: View {
    let section: ReportSectionModel

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { _, block in
                if block.templateID == "intention.echo" {
                    Text(block.text)
                        .font(.amHeadline.italic())
                        .foregroundStyle(Tokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Tokens.Space.xs)
                } else {
                    ReportBlockText(block: block, role: .caption)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - The full record (board 1c "Journal archive")

struct ReportRecordBlock: View {
    let section: ReportSectionModel
    let groups: [ReportRecordGroup]

    /// Groups past this rank start collapsed (the design's "+ N more" tail,
    /// as disclosure). The top clusters open because they are the story.
    static let expandedByDefault = 2

    @State private var expanded: Set<String> = []
    @State private var seeded = false
    @Environment(\.reportExportMode) private var exporting

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m - 4) {
            if let headline = section.headlineBlock {
                ReportBlockText(block: headline)
            }
            ForEach(groups) { group in
                ReportRecordGroupCard(
                    group: group,
                    isExpanded: !exporting && expanded.contains(group.id),
                    showsDisclosure: !exporting) {
                        toggle(group.id)
                    }
            }
        }
        .onAppear {
            guard !seeded else { return }
            seeded = true
            expanded = Set(groups.prefix(Self.expandedByDefault).map(\.id))
        }
    }

    private func toggle(_ id: String) {
        withAnimation(Motion.response) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }
}

struct ReportRecordGroupCard: View {
    let group: ReportRecordGroup
    let isExpanded: Bool
    let showsDisclosure: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if isExpanded {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(group.entries) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            CardDivider()
                                .padding(.bottom, Tokens.Space.m - 4)
                            Text(entry.at)
                                .font(.amCaption)
                                .foregroundStyle(Tokens.textTertiary)
                            Text(entry.text)
                                .font(.amBody)
                                .foregroundStyle(Tokens.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, Tokens.Space.m - 4)
                    }
                }
            }
        }
        .padding(ReportLayout.cardPadding - 2)
        .background(
            RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                .fill(Tokens.surfaceRaised)
        )
        .shadow(color: Tokens.cardShadow, radius: Tokens.cardShadowRadius,
                y: Tokens.cardShadowY)
    }

    private var header: some View {
        Button(action: onToggle) {
            HStack(spacing: Tokens.Space.s + 1) {
                Circle()
                    .fill(ReportPalette.threadTint(group.tintIndex))
                    .frame(width: 10, height: 10)
                if let label = group.label {
                    Text(label)
                        .font(.amBody.weight(.semibold))
                        .foregroundStyle(Tokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Text(ReportChrome.countTag(group.count))
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
                if showsDisclosure {
                    Image(systemName: "chevron.down")
                        .font(.amCaption.weight(.semibold))
                        .foregroundStyle(Tokens.textTertiary)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!showsDisclosure)
        .accessibilityLabel(Text(group.label ?? ReportChrome.countTag(group.count)))
        .accessibilityHint(showsDisclosure
                           ? Text(isExpanded ? "Collapses the entries"
                                             : "Expands the entries")
                           : Text(""))
    }
}

// MARK: - Footer and the hidden-note line

struct ReportFooterBlock: View {
    let section: ReportSectionModel

    var body: some View {
        VStack(spacing: Tokens.Space.s) {
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { _, block in
                Text(block.text)
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The one quiet line for every hidden section (the meta `hidden_note`).
struct ReportHiddenNoteLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.amCaption)
            .foregroundStyle(Tokens.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

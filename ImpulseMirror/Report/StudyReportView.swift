import SwiftUI

/// The long-scroll study report (0083 WP7, boards 1c/3a): one ScrollView
/// over the report document's sections in canonical order. Renders a
/// decoded `StudyReport` and NOTHING else — no store, no renderer call, no
/// week instance. Hidden sections render nothing except the one quiet
/// `hidden_note` line for the whole set.
///
/// Built beside the old card review (integration protocol rule 3), which
/// Wave 3's swap PR then deleted: this view is the review surface now, and
/// `StudyReportRouter` is how a ready-report notification lands on it.
struct StudyReportView: View {
    let model: StudyReportModel

    @State private var shareItem: ReportShareItem?
    @Environment(\.reportExportMode) private var exporting

    init(document: StudyReport) {
        self.model = StudyReportModel(document: document)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: ReportLayout.cardSpacing) {
                sectionViews
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, Tokens.Space.l)
            .padding(.bottom, Tokens.Space.xl)
            .frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .sheet(item: $shareItem) { item in
            ReportShareSheet(item: item)
        }
    }

    /// The section stack, shared between the scroll view and the whole-
    /// report export (which lays the same views into a plain VStack).
    @ViewBuilder var sectionViews: some View {
        ForEach(model.sections) { section in
            sectionView(section)
        }
        if let note = model.hiddenNote {
            ReportHiddenNoteLine(text: note)
                .padding(.top, Tokens.Space.s)
        }
    }

    @ViewBuilder
    private func sectionView(_ section: ReportSectionModel) -> some View {
        switch section.key {
        case .header:
            ReportCoverBlock(model: model, section: section) {
                share(.wholeReport)
            }
            .padding(.top, Tokens.Space.s)
            .padding(.bottom, Tokens.Space.m)

        case .sortSummary:
            if case .sortTallies(let more, let same, let less) = section.payload {
                card(section) {
                    ReportSortSummaryBlock(section: section, more: more,
                                           same: same, less: less)
                }
            }

        case .counts:
            if case .days(let days) = section.payload {
                card(section) {
                    ReportCountsBlock(section: section, days: days)
                }
            }

        case .rhythm:
            if case .hours(let values, let highlighted) = section.payload {
                card(section) {
                    ReportRhythmBlock(section: section, values: values,
                                      highlighted: highlighted)
                }
            }

        case .reasons:
            if case .threads(let threads) = section.payload {
                card(section) {
                    ReportThreadsBlock(section: section, threads: threads)
                }
            }

        case .quotes:
            card(section) { ReportQuotesBlock(section: section) }

        case .answersEcho:
            card(section) {
                VStack(alignment: .leading, spacing: Tokens.Space.s) {
                    ForEach(Array(section.blocks.enumerated()), id: \.offset) { _, block in
                        ReportBlockText(block: block, role: .body)
                    }
                }
            }

        case .anomalies:
            card(section) { ReportAnomaliesBlock(section: section) }

        case .doors:
            card(section) { ReportDoorsBlock(section: section) }

        case .shareCard:
            if case .shareStats(let stats) = section.payload {
                VStack(spacing: 0) {
                    ReportShareCardBlock(section: section, stats: stats)
                }
                .overlay(alignment: .topTrailing) {
                    if !exporting {
                        ReportShareButton { share(.section(section)) }
                            .environment(\.colorScheme, .dark)
                            .padding(Tokens.Space.m)
                    }
                }
            }

        case .intention:
            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                HStack(alignment: .firstTextBaseline) {
                    if let kicker = section.kicker {
                        Text(kicker)
                            .font(.amCaption.weight(.bold))
                            .kerning(1.1)
                            .foregroundStyle(ReportPalette.accent)
                    }
                    Spacer(minLength: 0)
                    if !exporting {
                        ReportShareButton { share(.section(section)) }
                    }
                }
                ReportIntentionBlock(section: section)
            }
            .padding(ReportLayout.cardPadding)
            .background(
                RoundedRectangle(cornerRadius: Tokens.cardRadius,
                                 style: .continuous)
                    .fill(ReportPalette.intentionGround)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.cardRadius,
                                 style: .continuous)
                    .strokeBorder(ReportPalette.intentionBorder,
                                  lineWidth: Tokens.outlineWidth)
            )

        case .fullRecord:
            if case .record(let groups) = section.payload {
                VStack(alignment: .leading, spacing: Tokens.Space.m - 4) {
                    HStack(alignment: .firstTextBaseline) {
                        if let kicker = section.kicker {
                            Text(kicker)
                                .font(.amCaption.weight(.bold))
                                .kerning(1.1)
                                .foregroundStyle(Tokens.textTertiary)
                        }
                        Spacer(minLength: 0)
                        if !exporting {
                            ReportShareButton { share(.section(section)) }
                        }
                    }
                    ReportRecordBlock(section: section, groups: groups)
                }
                .padding(.top, Tokens.Space.m)
            }

        case .footer:
            ReportFooterBlock(section: section)
                .padding(.top, Tokens.Space.m)

        case .delta, .archive:
            // Stubs in v1; the renderer hides them, and a visible one still
            // has no design — render nothing rather than invent.
            EmptyView()
        }
    }

    /// The standard card wrapper: kicker row + share affordance + content.
    private func card<Content: View>(
        _ section: ReportSectionModel,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        ReportSectionCard(kicker: section.kicker,
                          onShare: { share(.section(section)) },
                          content: content)
    }

    // MARK: - Share

    private func share(_ scope: ReportShareScope) {
        guard let item = ReportShareRender.item(for: scope, model: model) else { return }
        shareItem = item
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Dense, light") {
    NavigationStack {
        StudyReportView(document: ReportGoldens.dense())
    }
}

#Preview("Dense, dark") {
    NavigationStack {
        StudyReportView(document: ReportGoldens.dense())
    }
    .preferredColorScheme(.dark)
}

#Preview("Dense, XL type") {
    NavigationStack {
        StudyReportView(document: ReportGoldens.dense())
    }
    .environment(\.dynamicTypeSize, .xLarge)
}

#Preview("Sparse, light") {
    NavigationStack {
        StudyReportView(document: ReportGoldens.sparse())
    }
}

#Preview("Sparse, dark") {
    NavigationStack {
        StudyReportView(document: ReportGoldens.sparse())
    }
    .preferredColorScheme(.dark)
}
#endif

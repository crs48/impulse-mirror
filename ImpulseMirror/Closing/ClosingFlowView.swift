import SwiftUI

/// The closing flow (0081 boards 2a-2d + 1b, design order intro → sort →
/// questions → quote pick → intention): one state-driven container over
/// `ClosingFlowModel`, resumable at every step via the draft callbacks.
///
/// Store-free by design (0083 WP6 DoD: previewable from fixtures alone): the
/// host owns persistence — `onDraftChanged` lands in `ClosingDraftStore`,
/// `onFinish` lands in `StudyStore.markClosingComplete` and clears the
/// draft, `onPause` dismisses.
struct ClosingFlowView: View {
    @State private var model: ClosingFlowModel
    var onDraftChanged: (ClosingDraft) -> Void
    var onFinish: (ClosingOutcome) -> Void
    var onPause: () -> Void

    init(context: ClosingContext,
         draft: ClosingDraft? = nil,
         onDraftChanged: @escaping (ClosingDraft) -> Void = { _ in },
         onFinish: @escaping (ClosingOutcome) -> Void = { _ in },
         onPause: @escaping () -> Void = {}) {
        _model = State(initialValue: ClosingFlowModel(context: context, draft: draft))
        self.onDraftChanged = onDraftChanged
        self.onFinish = onFinish
        self.onPause = onPause
    }

    var body: some View {
        Group {
            switch model.step {
            case .intro:
                ClosingIntroView(model: model, onPause: onPause)
            case .sort:
                PileSortView(model: model, onPause: onPause)
            case .questions:
                ClosingQuestionsView(model: model)
            case .quotePick:
                QuotePickView(model: model)
            case .intention, .finished:
                IntentionView(model: model) { onFinish(model.finish()) }
            }
        }
        .background(Tokens.surface.ignoresSafeArea())
        .onAppear { model.onDraftChanged = onDraftChanged }
    }
}

/// Board 2a: the frame that releases judgment before a single pile is
/// sorted — the count, a readable sample from the largest pile, and the
/// aim line.
struct ClosingIntroView: View {
    @Bindable var model: ClosingFlowModel
    var onPause: () -> Void

    private var sample: SortUnit? { model.context.units.max(by: { $0.count < $1.count }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(ClosingCopy.pause) { onPause() }
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .buttonStyle(.plain)
                Spacer()
                Button(ClosingCopy.skip) { model.skipSort() }
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, Tokens.gutter)

            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                SurveyEyebrow(text: ClosingCopy.closingEyebrow(weekIndex: model.context.weekIndex))
                Text(ClosingCopy.introTitle(reasons: model.context.reasonsCount))
                    .font(.amDisplay)
                    .foregroundStyle(Tokens.textPrimary)
                Text(ClosingCopy.introBody(reasons: model.context.reasonsCount,
                                           piles: model.context.units.count))
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, Tokens.Space.l)

            Spacer(minLength: Tokens.Space.m)

            if let sample {
                sampleCard(sample)
                    .padding(.horizontal, Tokens.Space.xl)
            }

            Spacer(minLength: Tokens.Space.m)

            Text(ClosingCopy.introFrameLine)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .padding(.bottom, Tokens.Space.m)

            ActionStack {
                PrimaryAction(ClosingCopy.startSorting) { model.startSorting() }
            }
        }
    }

    private func sampleCard(_ unit: SortUnit) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                HStack(spacing: Tokens.Space.s) {
                    Text(unit.name)
                        .font(.amLabel)
                        .foregroundStyle(Tokens.textPrimary)
                    Spacer()
                    Text(ClosingCopy.pileCount(unit.count))
                        .font(.amCaption.weight(.bold))
                        .foregroundStyle(Tokens.textSecondary)
                }
                ForEach(unit.entries.prefix(2)) { entry in
                    Text("\u{201C}\(entry.text)\u{201D}")
                        .font(.amBody)
                        .foregroundStyle(Tokens.textPrimary)
                        .lineLimit(3)
                }
                Text(ClosingCopy.sampleCaption(count: unit.count))
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textTertiary)
            }
            .padding(Tokens.Space.m)
        }
    }
}

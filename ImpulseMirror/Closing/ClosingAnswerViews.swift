import SwiftUI

/// Board 1b: up to three detector questions, one active at a time — the
/// observation line as a small chip over the question, a speak-or-type
/// answer, each question individually skippable. The words the cards carry
/// come from the frozen templates via the findings' fills; this view
/// composes nothing.
struct ClosingQuestionsView: View {
    @Bindable var model: ClosingFlowModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.m) {
                    SurveyEyebrow(text: ClosingCopy.closingEyebrow(weekIndex: model.context.weekIndex))
                    Text(ClosingCopy.questionsTitle)
                        .font(.amHeadline)
                        .foregroundStyle(Tokens.textPrimary)
                    Text(ClosingCopy.questionsSubtitle)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)

                    ForEach(Array(model.context.questions.enumerated()),
                            id: \.element.id) { index, question in
                        questionCard(index: index, question: question)
                    }
                }
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.l)
                .padding(.bottom, Tokens.Space.l)
            }

            ActionStack {
                SecondaryAction(ClosingCopy.skipQuestion) { model.skipCurrentQuestion() }
                PrimaryAction(ClosingCopy.continueTitle) { model.answerCurrentQuestion() }
            }
        }
    }

    @ViewBuilder
    private func questionCard(index: Int, question: ClosingQuestion) -> some View {
        if index == model.questionIndex {
            Card {
                VStack(alignment: .leading, spacing: Tokens.Space.m) {
                    observationChip(question.observation, active: true)
                    Text(question.question)
                        .font(.amBody.weight(.semibold))
                        .foregroundStyle(Tokens.textPrimary)
                    SpeakOrTypeField(text: $model.questionDraft,
                                     onVoiceContribution: model.noteQuestionVoiceContribution,
                                     onKeyboardContribution: model.noteQuestionKeyboardContribution)
                }
                .padding(Tokens.Space.m)
            }
        } else {
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                observationChip(question.observation, active: false)
                Text(question.question)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                if index < model.questionIndex,
                   let answer = model.answers.first(where: { $0.detectorId == question.id }) {
                    Text(answer.text)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .italic()
                }
            }
            .padding(Tokens.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                    .fill(Tokens.surfaceRaised.opacity(0.55))
            )
        }
    }

    private func observationChip(_ text: String, active: Bool) -> some View {
        Text(text)
            .font(.amCaption)
            .foregroundStyle(active ? Tokens.onChip : Tokens.textSecondary)
            .padding(.horizontal, Tokens.Space.s + 2)
            .padding(.vertical, Tokens.Space.xs + 1)
            .background(Capsule().fill(active ? Tokens.chip : Tokens.surface))
            .overlay {
                if !active {
                    Capsule().strokeBorder(Tokens.divider, lineWidth: 1)
                }
            }
    }
}

/// Gate D3: the share-card title is the USER'S pick from `quotes.top` —
/// presented verbatim with their timestamps, never generated, skippable.
struct QuotePickView: View {
    @Bindable var model: ClosingFlowModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button(ClosingCopy.skip) { model.skipQuotePick() }
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, Tokens.gutter)

            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.m) {
                    SurveyEyebrow(text: ClosingCopy.closingEyebrow(weekIndex: model.context.weekIndex))
                    Text(ClosingCopy.quotePickTitle)
                        .font(.amHeadline)
                        .foregroundStyle(Tokens.textPrimary)
                    Text(ClosingCopy.quotePickSubtitle)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)

                    ForEach(model.context.quoteOptions) { option in
                        quoteCard(option)
                    }

                    Text(ClosingCopy.quotePickSkipNote)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textTertiary)
                }
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.s)
                .padding(.bottom, Tokens.Space.l)
            }

            ActionStack {
                PrimaryAction(ClosingCopy.continueTitle) { model.confirmQuotePick() }
            }
        }
    }

    private func quoteCard(_ option: QuoteOption) -> some View {
        let selected = model.shareCardQuoteId == option.id
        return Button { model.pickQuote(option.id) } label: {
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text("\u{201C}\(option.text)\u{201D}")
                    .font(.amBody)
                    .foregroundStyle(selected ? Tokens.onChip : Tokens.textPrimary)
                    .multilineTextAlignment(.leading)
                Text(option.caption)
                    .font(.amCaption)
                    .foregroundStyle(selected ? Tokens.onChip.opacity(0.7) : Tokens.textTertiary)
            }
            .padding(Tokens.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                    .fill(selected ? Tokens.chip : Tokens.surfaceRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                    .strokeBorder(selected ? Tokens.outlineOnChip : Tokens.outline,
                                  lineWidth: Tokens.outlineWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: Tokens.cardRadius,
                                           style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The intention screen (board 3a's Week-2 card, inside the closing): door
/// chips seed the text when doors exist, free text either way, and the
/// finish CTA that marks the closing complete.
struct IntentionView: View {
    @Bindable var model: ClosingFlowModel
    var onFinish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.m) {
                    SurveyEyebrow(text: ClosingCopy.closingEyebrow(weekIndex: model.context.weekIndex))
                    Text(ClosingCopy.intentionTitle)
                        .font(.amHeadline)
                        .foregroundStyle(Tokens.textPrimary)
                    if !model.context.intentionOptions.isEmpty {
                        Text(ClosingCopy.intentionSubtitle)
                            .font(.amBody)
                            .foregroundStyle(Tokens.textSecondary)
                        ClosingChipFlow {
                            ForEach(model.context.intentionOptions) { option in
                                Chip(option.label,
                                     isSelected: model.intentionDoorId == option.doorID
                                                 && model.intentionText == option.label) {
                                    model.chooseIntention(option)
                                }
                            }
                        }
                    }

                    Card {
                        SpeakOrTypeField(text: $model.intentionText,
                                         prompt: ClosingCopy.intentionPlaceholder)
                            .padding(Tokens.Space.m)
                    }
                    .onChange(of: model.intentionText) { _, _ in
                        model.intentionTextEdited()
                    }
                }
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.l)
                .padding(.bottom, Tokens.Space.l)
            }

            Text(ClosingCopy.intentionFootnote)
                .font(.amCaption)
                .foregroundStyle(Tokens.textTertiary)
                .frame(maxWidth: .infinity)
                .padding(.bottom, Tokens.Space.s)

            ActionStack {
                PrimaryAction(ClosingCopy.finish) { onFinish() }
            }
        }
    }
}

/// Left-aligned wrapping flow for the intention chips — the
/// `GuidedDrawer.ChipFlow` layout, duplicated because that one is private to
/// its file and Reflection/ is outside WP6's surface. If a third copy ever
/// threatens, promote ONE into DesignSystem and delete both.
struct ClosingChipFlow: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = rows(subviews, maxWidth: maxWidth)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        let width = proposal.width ?? rows.map(\.width).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y),
                                      anchor: .topLeading,
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(_ subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty && needed > maxWidth {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

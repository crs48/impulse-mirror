import SwiftUI

/// Boards 2b/2c: the pile sort. NO swiping — the pile is a scrollable list
/// with every entry readable (verbatim, timestamped), and the three buttons
/// decide. Undo lives beside them and in the toast the last verdict leaves
/// behind. Pause exits; the draft the host is persisting is the resume.
struct PileSortView: View {
    @Bindable var model: ClosingFlowModel
    var onPause: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(ClosingCopy.sortProgress(index: model.currentUnitIndex + 1,
                                              total: model.context.units.count))
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
                Spacer()
                Button(ClosingCopy.pause) { onPause() }
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, Tokens.gutter)

            progressBar
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.s)

            if let last = model.lastSortStep {
                undoToast(last)
                    .padding(.top, Tokens.Space.s)
                    .frame(maxWidth: .infinity)
            }

            if let unit = model.currentUnit {
                pileCard(unit)
                    .padding(.horizontal, Tokens.gutter)
                    .padding(.top, Tokens.Space.m)
            }

            verdictBar
                .padding(.horizontal, Tokens.gutter)
                .padding(.vertical, Tokens.Space.m)
        }
        .animation(.snappy(duration: 0.2), value: model.currentUnitIndex)
    }

    /// The 2b two-capsule progress track: done piles as ink, the rest muted.
    private var progressBar: some View {
        GeometryReader { geo in
            let total = max(1, model.context.units.count)
            let done = CGFloat(model.currentUnitIndex) / CGFloat(total)
            HStack(spacing: 4) {
                Capsule().fill(Tokens.chartPrimary)
                    .frame(width: max(4, geo.size.width * done))
                Capsule().fill(Tokens.chartMuted)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private func undoToast(_ last: (unit: SortUnit, verdict: WeekInstance.SortVerdict)) -> some View {
        HStack(spacing: Tokens.Space.s) {
            Text(ClosingCopy.toast(name: last.unit.name,
                                   verdict: verdictLabel(last.verdict)))
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
            Button(ClosingCopy.undo) { model.undoLastVerdict() }
                .font(.amCaption.weight(.bold))
                .foregroundStyle(Tokens.textPrimary)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.vertical, Tokens.Space.s)
        .background(Capsule().fill(Tokens.surfaceRaised))
        .overlay(Capsule().strokeBorder(Tokens.divider, lineWidth: 1))
    }

    private func pileCard(_ unit: SortUnit) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                    HStack(spacing: Tokens.Space.s) {
                        Text(unit.name)
                            .font(.amLabel)
                            .foregroundStyle(Tokens.textPrimary)
                        Spacer()
                        Text(ClosingCopy.pileCount(unit.count))
                            .font(.amCaption.weight(.bold))
                            .foregroundStyle(Tokens.textSecondary)
                    }
                    Text(ClosingCopy.pileSubtitle(count: unit.count))
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textTertiary)
                }
                .padding(Tokens.Space.m)

                CardDivider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(unit.entries.enumerated()), id: \.element.id) { index, entry in
                            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                                Text(StudyFormat.timeCaption(entry.at))
                                    .font(.amCaption)
                                    .foregroundStyle(Tokens.textTertiary)
                                Text("\u{201C}\(entry.text)\u{201D}")
                                    .font(.amBody)
                                    .foregroundStyle(Tokens.textPrimary)
                            }
                            .padding(.vertical, Tokens.Space.s)
                            if index < unit.entries.count - 1 { CardDivider() }
                        }
                    }
                    .padding(.horizontal, Tokens.Space.m)
                    .padding(.bottom, Tokens.Space.s)
                }
            }
        }
        // The card takes the room between header and buttons; the list
        // scrolls inside it (2b: every entry readable before judging).
        .frame(maxHeight: .infinity)
    }

    /// Undo disc + the three verdict capsules. Token ink only — the boards'
    /// rose/green tints await DesignSystem tokens (WP7 coordination); the
    /// labels carry the meaning meanwhile.
    private var verdictBar: some View {
        HStack(spacing: Tokens.Space.s + 2) {
            Button { model.undoLastVerdict() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(model.sortSteps.isEmpty
                                     ? Tokens.textTertiary : Tokens.textPrimary)
                    .frame(width: Tokens.secondaryHeight, height: Tokens.secondaryHeight)
                    .background(Circle().fill(Tokens.surfaceRaised))
                    .overlay(Circle().strokeBorder(Tokens.outline,
                                                   lineWidth: Tokens.outlineWidth))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(model.sortSteps.isEmpty)
            .accessibilityLabel(ClosingCopy.undoLast)

            verdictButton(ClosingCopy.less, .less)
            verdictButton(ClosingCopy.same, .same)
            verdictButton(ClosingCopy.more, .more)
        }
    }

    private func verdictButton(_ title: String,
                               _ verdict: WeekInstance.SortVerdict) -> some View {
        Button { model.applyVerdict(verdict) } label: {
            Text(title)
                .font(.amAction)
                .foregroundStyle(Tokens.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: Tokens.secondaryHeight)
                .background(Capsule().fill(Tokens.surfaceRaised))
                .overlay(Capsule().strokeBorder(Tokens.outline,
                                                lineWidth: Tokens.outlineWidth))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func verdictLabel(_ verdict: WeekInstance.SortVerdict) -> String {
        switch verdict {
        case .less: return ClosingCopy.less
        case .same: return ClosingCopy.same
        case .more: return ClosingCopy.more
        }
    }
}

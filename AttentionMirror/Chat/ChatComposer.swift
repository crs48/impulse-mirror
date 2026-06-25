import SwiftUI

/// The chat input cluster (0018, restyled in 0021): a **floating Liquid-Glass**
/// composer. The chat bar (glass text field + glass mic/send) hovers over the
/// transcript, which scrolls translucently underneath; the auto-suggestions are
/// **bare glass buttons stacked vertically on the right**; and the **Open <app>**
/// button is pinned, prominent, and bottom-leading so it's always in the same
/// easily-reachable spot. Everything sits in one `GlassEffectContainer` so the glass
/// blends as a system. Purely presentational; `ReflectionChatView` owns all state.
struct ChatComposer: View {
    var chips: [ReplyChip]
    @Binding var draft: String
    var isRecording: Bool
    var recordHint: String
    @FocusState.Binding var fieldFocused: Bool
    var onChip: (ChatAction) -> Void
    var onSend: () -> Void
    var onHoldStart: () -> Void
    var onHoldEnd: () -> Void

    private let maxVisibleSuggestions = 4
    private let suggestionRowHeight: CGFloat = 48

    private var draftIsEmpty: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // Three roles (0021): the pinned Open action; always-visible secondary actions
    // (breather, put it down); and the scrollable contextual suggestions (reasons /
    // replies / go-deeper).
    private func isOpen(_ chip: ReplyChip) -> Bool {
        if case .proceed = chip.action { return true } else { return false }
    }
    private func isPersistentAction(_ chip: ReplyChip) -> Bool {
        switch chip.action { case .breather, .leave: return true; default: return false }
    }
    private var openChip: ReplyChip? { chips.first(where: isOpen) }
    private var persistentActions: [ReplyChip] { chips.filter(isPersistentAction) }
    private var suggestions: [ReplyChip] { chips.filter { !isOpen($0) && !isPersistentAction($0) } }
    // While typing, collapse the contextual suggestions — you're composing, not tapping.
    private var showSuggestions: Bool { !fieldFocused && !suggestions.isEmpty }
    private var hasActionRow: Bool {
        openChip != nil || !persistentActions.isEmpty || showSuggestions
    }

    var body: some View {
        GlassGroup(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if hasActionRow {
                    HStack(alignment: .bottom, spacing: 10) {
                        if let openChip { glassButton(openChip) }   // pinned, bottom-leading
                        Spacer(minLength: 8)
                        rightColumn                                  // suggestions + pinned actions
                    }
                }
                inputRow
            }
            .padding(.horizontal)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
    }

    /// The right-side column: scrollable contextual suggestions on top, then the
    /// always-visible secondary actions (breather, put it down) pinned beneath them.
    private var rightColumn: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if showSuggestions { suggestionStack }
            ForEach(persistentActions) { chip in glassButton(chip) }
        }
    }

    // MARK: Suggestions — vertical stack, capped + scrollable

    private var suggestionStack: some View {
        Group {
            if suggestions.count > maxVisibleSuggestions {
                ScrollView(.vertical, showsIndicators: false) { suggestionList }
                    .frame(maxHeight: suggestionRowHeight * CGFloat(maxVisibleSuggestions))
            } else {
                suggestionList
            }
        }
    }

    private var suggestionList: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(suggestions) { chip in glassButton(chip) }
        }
        .animation(.bouncy, value: suggestions)   // the set morphs as the turn changes
    }

    // MARK: A bare glass button (plain, or tinted/prominent for Open)

    private func glassButton(_ chip: ReplyChip) -> some View {
        Button { onChip(chip.action) } label: {
            GlassControl(shape: Capsule(), tint: chip.prominent ? .accentColor : nil) {
                HStack(spacing: 5) {
                    if let symbol = chip.symbol { Image(systemName: symbol) }
                    Text(chip.label)
                    if let detail = chip.detail {
                        Text(detail)
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(.subheadline, design: .rounded).weight(chip.prominent ? .semibold : .regular))
                .foregroundStyle(chip.prominent ? Color.accentColor : Color.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)        // ≥44pt touch target (HIG)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Input row — glass field + glass mic/send

    private var inputRow: some View {
        HStack(spacing: 10) {
            if isRecording { recordingPill } else { field }
            trailing
        }
    }

    private var field: some View {
        GlassControl(shape: Capsule(), interactive: false) {
            TextField("Write your reason…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .font(.system(.body, design: .rounded))
                .focused($fieldFocused)
                .submitLabel(.send)
                .onSubmit(onSend)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
    }

    private var recordingPill: some View {
        GlassControl(shape: Capsule(), interactive: false) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .symbolEffect(.pulse, isActive: true)
                    .foregroundStyle(.red)
                Text(recordHint)
                    .font(.system(.callout, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder private var trailing: some View {
        if draftIsEmpty {
            // Press-and-hold to record; release to transcribe + send.
            GlassControl(shape: Circle()) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isRecording ? Color.red : Color.accentColor)
                    .frame(width: 46, height: 46)
            }
            .scaleEffect(isRecording ? 1.12 : 1)
            .animation(.snappy, value: isRecording)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in onHoldStart() }
                    .onEnded { _ in onHoldEnd() }
            )
            .accessibilityLabel("Hold to record a voice reason")
        } else {
            Button(action: onSend) {
                GlassControl(shape: Circle(), tint: .accentColor) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 46, height: 46)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send")
        }
    }
}

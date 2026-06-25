import SwiftUI

/// Reports the input bar's measured height up the view tree (0022) so the
/// suggestions overlay can sit just above it.
struct InputBarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 64
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Reports the suggestions overlay's measured **size** (0022) so the transcript's
/// `ChatWrapLayout` can flow its messages around the recommendations' bottom-right
/// rectangle (width + height).
struct SuggestionsSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// The chat input bar (0018, restyled 0021/0022): a glass text field with a
/// press-and-hold mic / send button. This is the only part that *reserves* space at
/// the bottom; the suggestions (`ChatSuggestions`) overlay the conversation above it.
/// Purely presentational — `ReflectionChatView` owns all state.
struct ChatInputBar: View {
    @Binding var draft: String
    var isRecording: Bool
    var recordHint: String
    @FocusState.Binding var fieldFocused: Bool
    var onSend: () -> Void
    var onHoldStart: () -> Void
    var onHoldEnd: () -> Void

    private var draftIsEmpty: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        GlassGroup(spacing: 12) {
            HStack(spacing: 10) {
                if isRecording { recordingPill } else { field }
                trailing
            }
        }
        .padding(.horizontal)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(GeometryReader { g in
            Color.clear.preference(key: InputBarHeightKey.self, value: g.size.height)
        })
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

/// The suggestion + Open cluster (0022). Everything lives on the **right**: the
/// **Open <app>** button is pinned at the bottom-right (just above the input bar),
/// and every other suggestion stacks **going up** above it in a scroll. Rendered as
/// a bottom-trailing **overlay** so it floats *over* the conversation — Liquid Glass
/// gives the separation, so there's no extra chrome or gradient. Pills are
/// single-line and may grow to the full screen width so labels never wrap.
struct ChatSuggestions: View {
    var chips: [ReplyChip]
    var collapsed: Bool                 // while typing, show only Open
    var onChip: (ChatAction) -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let maxVisible = 5           // cap the recommendations; scroll beyond
    private let rowHeight: CGFloat = 50

    private func isOpen(_ chip: ReplyChip) -> Bool {
        if case .proceed = chip.action { return true } else { return false }
    }
    private var openChip: ReplyChip? { chips.first(where: isOpen) }
    /// Most-relevant nearest the bottom (closest to Open / the thumb). The
    /// widest-at-bottom "staircase" ordering (0022 v2) is deferred — v1 orders by
    /// relevance and the chat flows around the rectangle bounding box.
    private var others: [ReplyChip] { chips.filter { !isOpen($0) }.reversed() }

    var body: some View {
        // Size to the pills' content (right side only) so the empty left area isn't
        // part of the overlay — taps/scrolls there fall through to the chat scroll
        // view; only the recommendations feed itself scrolls when touched (0022).
        GlassGroup(spacing: 12) {
            VStack(alignment: .trailing, spacing: 8) {
                if !collapsed && !others.isEmpty { suggestionStack }
                if let openChip { openButton(openChip) }      // pinned bottom-right
            }
            .animation(reduceMotion ? nil : .bouncy, value: chips)
        }
        .background(GeometryReader { g in
            Color.clear.preference(key: SuggestionsSizeKey.self, value: g.size)
        })
    }

    /// The reasons/replies stack. Sizes to content when it fits (so the measured
    /// cluster height is accurate); only becomes a capped scroll when it overflows
    /// `maxVisible` rows.
    @ViewBuilder private var suggestionStack: some View {
        let pills = VStack(alignment: .trailing, spacing: 8) {
            ForEach(others) { suggestionPill($0) }
        }
        if others.count > maxVisible {
            ScrollView(.vertical, showsIndicators: false) { pills }
                .frame(maxHeight: rowHeight * CGFloat(maxVisible))
                .fixedSize(horizontal: true, vertical: false)
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(.bottom)
        } else {
            pills
        }
    }

    /// A single-line neutral glass pill that sizes to its content (may grow to the
    /// full width if the label is long), right-aligned.
    private func suggestionPill(_ chip: ReplyChip) -> some View {
        Button { onChip(chip.action) } label: {
            GlassControl(shape: Capsule()) {
                HStack(spacing: 5) {
                    if let symbol = chip.symbol { Image(systemName: symbol) }
                    Text(chip.label).lineLimit(1)
                    if let detail = chip.detail {
                        Text(detail)
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)   // one line; grow to content width
    }

    /// The pinned **Open** button — a prominent (tinted-fill) glass button with a
    /// contrasting label, so the text is always legible (the prior accent-on-accent
    /// version read as a blank blue pill on device).
    @ViewBuilder private func openButton(_ chip: ReplyChip) -> some View {
        let content = HStack(spacing: 5) {
            if let symbol = chip.symbol { Image(systemName: symbol) }
            Text(chip.label).lineLimit(1)
        }
        .font(.system(.subheadline, design: .rounded).weight(.semibold))

        if #available(iOS 26, *), !reduceTransparency {
            Button { onChip(.proceed) } label: { content }
                .buttonStyle(.glassProminent)        // frosted accent fill + white label
                .tint(.accentColor)
                .fixedSize(horizontal: true, vertical: false)
        } else {
            Button { onChip(.proceed) } label: {
                content
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
            }
            .background(Color.accentColor, in: Capsule())
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}

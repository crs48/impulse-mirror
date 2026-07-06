import SwiftUI

/// Reports the transcript's viewport height (0023) so short threads bottom-align
/// (sit just above the dock) instead of clinging to the top of the scroll view.
struct TranscriptHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Reports the recommendation flow's natural height (0023) so the dock caps it
/// with an internal scroll past `maxFlowHeight`, keeping Open + the input bar
/// visible even with a long menu or large Dynamic Type.
struct FlowHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The chat input bar (0018, restyled 0021/0023): a glass text field with a
/// press-and-hold mic / send button. It sits at the very bottom of the dock
/// (below the recommendations) inside the space-reserving bottom `safeAreaInset`
/// (no bar background, 0023). Purely presentational — `ReflectionChatView` owns all state.
struct ChatInputBar: View {
    @Binding var draft: String
    var isRecording: Bool
    var recordHint: String
    @FocusState.Binding var fieldFocused: Bool
    var onSend: () -> Void
    var onHoldStart: () -> Void
    var onHoldEnd: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                // An `axis: .vertical` field inserts a newline on Return and never
                // fires `.onSubmit`, so the keyboard's Send key did nothing. Treat a
                // single trailing newline (one char appended = a real Return keystroke,
                // not a multi-line paste) as Send; the field still wraps to 4 lines.
                .onChange(of: draft) { oldValue, newValue in
                    guard newValue.count == oldValue.count + 1, newValue.hasSuffix("\n") else { return }
                    draft = String(newValue.dropLast())
                    onSend()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
    }

    private var recordingPill: some View {
        GlassControl(shape: Capsule(), interactive: false) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .symbolEffect(.pulse, isActive: !reduceMotion)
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
            .scaleEffect(isRecording && !reduceMotion ? 1.12 : 1)
            .animation(reduceMotion ? nil : .snappy, value: isRecording)
            // 0030 — push-to-talk feel: a firmer bump when recording engages, a lighter
            // one on release. Matches the legacy full-screen recorder, which the chat
            // composer had been missing.
            .sensoryFeedback(trigger: isRecording) { _, recording in
                recording ? .impact(weight: .medium) : .impact(weight: .light, intensity: 0.6)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in onHoldStart() }
                    .onEnded { _ in onHoldEnd() }
            )
            .accessibilityLabel("Hold to record a voice reason")
        } else {
            // A filled accent circle with a WHITE arrow — the prior accent arrow on
            // accent-tinted glass read as a blank blue circle (the same accent-on-accent
            // trap that hit the Open button in 0021).
            Button(action: onSend) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Color.accentColor, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send")
        }
    }
}

/// The bottom **recommendation dock** (0023, reflowed 0025). The contextual chips
/// wrap into rows (`DockFlowLayout`) with the **Open <app>** button pinned
/// bottom-**right** as a trailing accessory — and when the last chip row has room,
/// Open shares it (a suggestion sits to its left) instead of owning a whole row, so
/// the dock takes less vertical space. There is no fixed every-turn menu: only the
/// in-the-moment chips (reasons, the dialogue node's own choices, Go deeper, and a
/// breather / put-it-down only at the close) plus Open. Hosted *inside* the bottom
/// space-reserving `safeAreaInset` (see `ReflectionChatView`) with no bar
/// background, so the glass chips float in the feed, reserve space, and rise above
/// the keyboard with the input bar — the chat rests above them and scrolls
/// translucently beneath.
struct RecommendationDock: View {
    var chips: [ReplyChip]
    var compact: Bool = false           // field focused — keep the dock short so it + the keyboard leave room for the transcript
    var onChip: (ChatAction) -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Cap the flowing chips; past this the flow scrolls internally so Open + the
    /// input bar stay visible even with a long menu / large Dynamic Type. The normal
    /// menu (~5 wrapped rows) shows in full; while the field is focused the cap drops
    /// to ~2 rows so the dock + keyboard don't crowd out the transcript on small phones
    /// — the chips stay visible (and scroll) rather than collapsing away.
    private var maxFlowHeight: CGFloat { compact ? 120 : 280 }
    @State private var flowHeight: CGFloat = 0

    private func isOpen(_ chip: ReplyChip) -> Bool {
        if case .proceed = chip.action { return true } else { return false }
    }
    private var openChip: ReplyChip? { chips.first(where: isOpen) }
    /// Natural reading order (most-relevant top-left first); Open is pinned
    /// separately so it never moves as the contextual chips reflow.
    private var contextual: [ReplyChip] { chips.filter { !isOpen($0) } }

    var body: some View {
        GlassGroup(spacing: 12) {
            dock
                .padding(.horizontal)
                // Quick, non-overshooting settle. A `.bouncy` spring kept chips
                // moving for ~0.5s after they changed, during which a tap could land
                // where a chip *was* rather than where it ended up — part of why
                // suggestions felt like they needed several taps.
                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: chips)
        }
    }

    /// The contextual chips flow into rows with **Open** pinned bottom-right as the
    /// trailing accessory — sharing the last row when there's space, so a suggestion
    /// can sit to Open's left rather than Open owning a whole row (0025).
    @ViewBuilder private var dock: some View {
        if let openChip {
            capped {
                DockFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(contextual) { suggestionPill($0) }
                    openButton(openChip)            // LAST subview = the pinned accessory
                }
            }
        } else if !contextual.isEmpty {
            capped {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(contextual) { suggestionPill($0) }
                }
            }
        }
    }

    /// Sizes to content; only becomes a capped internal scroll when the wrapped rows
    /// exceed `maxFlowHeight` (measured locally). Bottom-anchored so Open (the last,
    /// bottom-right item) stays visible even when the menu scrolls at large Dynamic
    /// Type.
    private func capped<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let measured = content().background(GeometryReader { g in
            Color.clear.preference(key: FlowHeightKey.self, value: g.size.height)
        })
        return Group {
            if flowHeight > maxFlowHeight {
                ScrollView(.vertical, showsIndicators: true) { measured }
                    .frame(height: maxFlowHeight)
                    .scrollBounceBehavior(.basedOnSize)
                    .defaultScrollAnchor(.bottom)
            } else {
                measured
            }
        }
        .onPreferenceChange(FlowHeightKey.self) { flowHeight = $0 }
    }

    /// A single-line neutral glass pill that sizes to its content. No
    /// `.fixedSize(horizontal:)` — `FlowLayout` clamps an over-wide chip to the
    /// container so it truncates rather than overflowing.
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
            // Make the WHOLE capsule tappable — without this, a `.plain` button only
            // hit-tests the opaque text/icon, so taps on the pill's padding miss and
            // it feels like you have to tap a suggestion several times before it takes.
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // Speak just the label — the inline "· 4 this wk" stat reads as a detached
        // fragment to VoiceOver otherwise.
        .accessibilityLabel(chip.label)
    }

    /// The pinned **Open** button — a prominent (tinted-fill) glass button with a
    /// contrasting label, so the text is always legible (the prior accent-on-accent
    /// version read as a blank blue pill on device).
    @ViewBuilder private func openButton(_ chip: ReplyChip) -> some View {
        // No .fixedSize — at large Dynamic Type the label shrinks (minimumScaleFactor)
        // then truncates within the available width rather than clipping off-screen,
        // since Open is pinned in a trailing HStack inside the fixed-width dock.
        let content = HStack(spacing: 5) {
            if let symbol = chip.symbol { Image(systemName: symbol) }
            Text(chip.label).lineLimit(1).minimumScaleFactor(0.75)
        }
        .font(.system(.subheadline, design: .rounded).weight(.semibold))

        if #available(iOS 26, macOS 26, *), !reduceTransparency {
            Button { onChip(.proceed) } label: { content }
                .buttonStyle(.glassProminent)        // frosted accent fill + white label
                .tint(.accentColor)
        } else {
            Button { onChip(.proceed) } label: {
                content
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .contentShape(Capsule())     // whole pill tappable, not just the label glyphs
            }
            .background(Color.accentColor, in: Capsule())
            .buttonStyle(.plain)
        }
    }
}

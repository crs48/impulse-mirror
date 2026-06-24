import SwiftUI

/// The chat input bar (0018): a keyboard-free row of suggestion chips on top, then
/// a text field with a **press-and-hold mic**. The chips are the fast path — you
/// can resolve the whole intercept without ever raising the keyboard. Purely
/// presentational; the coordinator (`ReflectionChatView`) owns all state.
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

    private var draftIsEmpty: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 10) {
            if !chips.isEmpty { chipRow }
            inputRow
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(chips) { chip in
                    Button { onChip(chip.action) } label: {
                        GlassControl(shape: Capsule()) {
                            HStack(spacing: 5) {
                                if let symbol = chip.symbol { Image(systemName: symbol) }
                                Text(chip.label)
                                if let detail = chip.detail {
                                    Text(detail)
                                        .font(.system(.caption2, design: .rounded))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .font(.system(.subheadline, design: .rounded)
                                .weight(chip.prominent ? .semibold : .regular))
                            .foregroundStyle(chip.prominent ? Color.accentColor : Color.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var inputRow: some View {
        HStack(spacing: 10) {
            if isRecording {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .symbolEffect(.pulse, isActive: true)
                        .foregroundStyle(.red)
                    Text(recordHint)
                        .font(.system(.callout, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in: Capsule())
            } else {
                TextField("Write your reason…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .font(.system(.body, design: .rounded))
                    .focused($fieldFocused)
                    .submitLabel(.send)
                    .onSubmit(onSend)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            trailing
        }
    }

    @ViewBuilder private var trailing: some View {
        if draftIsEmpty {
            // Press-and-hold to record; release to transcribe + send.
            Image(systemName: "mic.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(isRecording ? Color.red : Color.accentColor))
                .scaleEffect(isRecording ? 1.18 : 1)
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
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send")
        }
    }
}

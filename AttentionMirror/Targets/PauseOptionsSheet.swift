import SwiftUI

/// The pause drawer (0035) — a bottom sheet in the group-chat-mute style, shared
/// by every zzz entry point (chat header, home toolbar, Settings): a header, a
/// plain-words description of what pausing does, then the duration options.
/// Chrome follows the WhatsApp mute sheet: no drag handle, a roomy header with a
/// circled ✕, and white cards on a grouped-gray sheet.
struct PauseOptionsSheet: View {
    var onPick: (PausePreset) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Scrollable so nothing ever clips (the fixed VStack overflowed the medium
        // detent and cut off both ends); bounce only engages if content overflows.
        ScrollView {
            content
                .padding(.horizontal)
                .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .drawerChrome()
        .compatDetents([.fraction(0.72), .large])
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                Text("Pause Attention Mirror")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(cardFill))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
            }
            .padding(.top, 22)
            .padding(.bottom, 2)

            Text("You won't be prompted to reflect while paused. App opens will still be counted in your dashboard.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)   // never truncate in the constrained sheet
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(cardFill)
                )

            VStack(spacing: 0) {
                ForEach(Array(PausePreset.allCases.enumerated()), id: \.element) { index, preset in
                    Button {
                        onPick(preset)
                        dismiss()
                    } label: {
                        Text(preset.label)
                            .font(.system(.body, design: .rounded))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 16)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if index < PausePreset.allCases.count - 1 {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(cardFill)
            )
        }
    }

    /// The card surface: white over the grouped-gray sheet on iOS, the window
    /// background on macOS (where sheets have no grouped styling).
    private var cardFill: Color {
        #if os(iOS)
        Color(.secondarySystemGroupedBackground)
        #else
        Color.platformBackground
        #endif
    }
}

private extension View {
    /// WhatsApp-style sheet chrome: grouped-gray backdrop, no drag handle.
    /// macOS sheets have neither concept, so it's a no-op there.
    func drawerChrome() -> some View {
        #if os(iOS)
        return self
            .presentationBackground(Color(.systemGroupedBackground))
            .presentationDragIndicator(.hidden)
        #else
        return self
        #endif
    }
}

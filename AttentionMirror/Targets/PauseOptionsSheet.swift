import SwiftUI

/// The pause drawer (0035) — a bottom sheet in the group-chat-mute style, shared
/// by every zzz entry point (chat header, home toolbar, Settings): a header, a
/// plain-words description of what pausing does, then the duration options.
struct PauseOptionsSheet: View {
    var onPick: (PausePreset) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                Text("Pause Attention Mirror")
                    .font(.system(.headline, design: .rounded))
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.platformSecondaryBackground))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
            }
            .padding(.top, 16)

            Text("You won't be prompted to reflect while paused. App opens will still be counted in the background.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)   // never truncate in the constrained sheet
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.platformSecondaryBackground)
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
                            .padding(.vertical, 14)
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
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.platformSecondaryBackground)
            )

            Spacer(minLength: 0)
        }
        .padding(.horizontal)
        .compatDetents([.medium, .large])
    }
}

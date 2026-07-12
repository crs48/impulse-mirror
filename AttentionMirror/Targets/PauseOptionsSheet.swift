import SwiftUI

/// The pause drawer (0035) — a bottom sheet in the group-chat-mute style, shared
/// by every zzz entry point (chat header, home toolbar, Settings): a header, a
/// plain-words description of what pausing does, then the duration options.
/// Chrome follows the WhatsApp mute sheet: no drag handle, a roomy header with a
/// circled ✕, and white cards on a grouped-gray sheet.
struct PauseOptionsSheet: View {
    var onPick: (PausePreset) -> Void
    @Environment(\.dismiss) private var dismiss

    /// Measured content height drives the detent, so the sheet hugs the content
    /// exactly: no clipping, no dead space. The initial value only matters for
    /// the first frame before measurement lands.
    @State private var contentHeight: CGFloat = 480

    var body: some View {
        // The ScrollView is a safety net for large accessibility text on small
        // screens; at the measured detent it never actually scrolls or bounces.
        ScrollView {
            content
                .padding(.horizontal)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    contentHeight = $0
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .drawerChrome()
        .compatDetents([.height(contentHeight)])
        .macSheetFrame()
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

    /// macOS sheets size to their content's ideal size, and a ScrollView has
    /// none — give the Mac a sensible fixed frame; a no-op on iOS.
    func macSheetFrame() -> some View {
        #if os(macOS)
        return frame(width: 420, height: 540)
        #else
        return self
        #endif
    }
}

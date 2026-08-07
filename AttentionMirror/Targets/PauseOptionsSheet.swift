import SwiftUI

/// The pause drawer (0035) — a bottom sheet in the mute style, shared by every
/// pause entry point (home toolbar, Settings, and since 0064 a single app's row):
/// a header, a plain-words description of what pausing does, then the duration
/// options. Chrome follows the WhatsApp mute sheet: no drag handle, a roomy
/// header with a circled ✕, and white cards on a grouped-gray sheet.
///
/// What is injected is the *scope*, never the copy: this sheet had drifted its
/// own wording of the counting sentence once already. It takes the app's name
/// (nil for the global pause) and asks `PausePhrase` for both the title and the
/// note, so a scope can be added here without a single string being written
/// twice.
struct PauseOptionsSheet: View {
    /// The app this drawer pauses, or nil for every mirror at once.
    var app: String? = nil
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
                // "Reflections", not "Attention Mirror": pausing stops the
                // question, never the counting (2026-08-07). Per-app scopes
                // pass the app's name in place of it.
                Text(PausePhrase.sheetTitle(app: app))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 48)   // clear of the ✕, for a long app name
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.amBody.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(cardFill))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Close")
                }
            }
            .padding(.top, 22)
            .padding(.bottom, 2)

            // The shared sentence (PausePhrase), not a local rewording: this
            // sheet had drifted its own copy of the counting note. Scoped to
            // the same app as the title, so a drawer that names Reddit does not
            // then explain what happens to "your apps".
            Text(PausePhrase.stillCountedNote(app: app))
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
                ForEach(Array(PausePreset.offered.enumerated()), id: \.element) { index, preset in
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
                    .buttonStyle(.pressable)
                    if index < PausePreset.offered.count - 1 {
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

    /// The card surface: a raised card over the sheet's paper backdrop
    /// (0060 — was the system's grouped-gray pairing).
    private var cardFill: Color { Tokens.surfaceRaised }
}

private extension View {
    /// WhatsApp-style sheet chrome: grouped-gray backdrop, no drag handle.
    /// macOS sheets have neither concept, so it's a no-op there.
    func drawerChrome() -> some View {
        #if os(iOS)
        return self
            .presentationBackground(Tokens.surface)   // 0060: paper, not grouped gray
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

import SwiftUI

/// One sentence and the one thing to do about it, on a block of sand. The
/// style picker's "notifications are off" note (0090), shared since the
/// cooldown page needed to say something very like it (0094).
///
/// Everything in it is `onChip` ink (device, 2026-09-07 — "error message looks
/// bad and illegible"). The trap is the one `Chip` already documents: the sand
/// does NOT darken at night, so `textPrimary`, which inverts to bone, is light
/// ink on a light card. Shipped that way this read as a blank sand block at
/// night with a ghost of a sentence on it, and its button — the one way out of
/// the state the note is about — was invisible entirely.
struct SandNote: View {
    let text: String
    let action: String
    let onAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            Text(text)
                .font(.amBody)
                .foregroundStyle(Tokens.onChip)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onAction) {
                Text(action)
                    .font(.amAction)
                    .foregroundStyle(Tokens.onChip)
                    .padding(.horizontal, Tokens.Space.l)
                    .padding(.vertical, Tokens.Space.xs)
                    // Grows with large text: at a fixed height it was cut off.
                    // Fixed OUTSIDE the frame, or a tight parent squeezes the
                    // outline back down and the words spill over it.
                    .frame(minHeight: Tokens.secondaryHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .overlay(
                        Capsule().strokeBorder(Tokens.outlineOnChip,
                                               lineWidth: Tokens.outlineWidth)
                    )
                    .contentShape(Capsule())
            }
            // `.pressable`, like every other bordered capsule in the app: the
            // plain style silently dropped the design system's press feedback.
            .buttonStyle(.pressable)
        }
        .padding(Tokens.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Tokens.bannerRadius, style: .continuous)
                .fill(Tokens.chip)
        )
    }
}

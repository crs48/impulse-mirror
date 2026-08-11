import SwiftUI

/// A tappable answer (0071): the guided drawer's key. Flat, hard-edged, and
/// only ever two states.
///
/// At rest it is a hairline outline on whatever ground it sits on. Chosen, it
/// fills with `Tokens.chip` — the same sand as the mic disc, which does not
/// darken at night, which is why the ink on it is `Tokens.onChip` and never
/// `Tokens.textPrimary` (that inverts to bone and would vanish into the sand).
///
/// **No shadow, no blur, no fade between the two states.** A chip is a flat
/// fill with a hard edge, like everything else on this screen; softness reads
/// as weakness here whatever colour it is wearing. The only motion is the
/// press scale the button style already gives it.
///
/// Sized to its label rather than to the row, so a five-option question wraps
/// into a shape you can scan instead of a list you have to read. The 44pt
/// floor is the tap target, not a look.
struct Chip: View {
    let label: String
    var isSelected = false
    let action: () -> Void

    init(_ label: String, isSelected: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.amBody)
                .foregroundStyle(isSelected ? Tokens.onChip : Tokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 20)
                .frame(minHeight: Tokens.secondaryHeight)
                .background(
                    Capsule().fill(isSelected ? Tokens.chip : Color.clear)
                )
                .overlay(
                    // Gone once filled: an outline around a sand capsule reads
                    // as a second edge on one object.
                    Capsule().stroke(isSelected ? Color.clear : Tokens.divider, lineWidth: 1)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

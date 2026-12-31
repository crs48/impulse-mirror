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
    /// The space on either side of the label. Less of it where a whole set has to
    /// stand on one line (0094, the Overview's five scales).
    var inset: CGFloat = 20
    let action: () -> Void

    init(_ label: String, isSelected: Bool = false, inset: CGFloat = 20, action: @escaping () -> Void) {
        self.label = label
        self.isSelected = isSelected
        self.inset = inset
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.amBody)
                .foregroundStyle(isSelected ? Tokens.onChip : Tokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, inset)
                .frame(minHeight: Tokens.secondaryHeight)
                .background(
                    Capsule().fill(isSelected ? Tokens.chip : Color.clear)
                )
                .overlay(
                    // The outline stays in BOTH states, and the fill is the
                    // whole of the state change. The first version dropped it
                    // when filled, on the theory that an outline around a sand
                    // capsule is a second edge on one object — but that made
                    // the chosen chip the only one in the row without a drawn
                    // edge, so the row's weight jumped around as you moved
                    // through it. One object, drawn once, coloured in when you
                    // pick it.
                    //
                    // `strokeBorder`, not `stroke`: stroke straddles the path
                    // and puts half the line outside the capsule, which at
                    // 1.5pt is visible against a neighbouring chip.
                    Capsule().strokeBorder(isSelected ? Tokens.outlineOnChip : Tokens.outline,
                                           lineWidth: Tokens.outlineWidth)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Left-aligned wrapping flow. The chips are sized to their labels, so a
/// five-option question becomes a shape you scan rather than a list you read;
/// an `HStack` would clip and a `VStack` would turn every question into a
/// menu. The setup guide's drawings wrap Shortcuts' sentences with it too, and
/// the Overview its scales (0094).
struct ChipFlow: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = rows(subviews, maxWidth: maxWidth)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        let width = proposal.width ?? rows.map(\.width).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = size(of: subviews[index], maxWidth: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y),
                                      anchor: .topLeading,
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    /// One wider than a whole row has to make do with the row. At the largest
    /// type, two of the drawer's chips ran off the screen (0094).
    private func size(of subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let size = subview.sizeThatFits(.unspecified)
        guard size.width > maxWidth else { return size }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(_ subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = size(of: subviews[index], maxWidth: maxWidth)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty && needed > maxWidth {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

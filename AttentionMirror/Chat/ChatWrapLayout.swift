import SwiftUI

/// Which way a chat row aligns / how the wrap layout treats it (0022).
enum BubbleRole {
    case leading    // assistant — hugs the left
    case trailing   // user — hugs the right (ends at the gutter, left of the recs)
    case fullWidth  // breather / typing — always full width, pushed above the exclusion
    case anchor     // zero-footprint marker pinned at the very bottom (scroll target)
}

struct BubbleRoleKey: LayoutValueKey {
    static let defaultValue: BubbleRole = .leading
}

/// Reports the transcript's viewport height (0022) so `ChatWrapLayout` can fill it
/// and bottom-align short conversations.
struct ChatViewportHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension View {
    /// Tags a chat row for `ChatWrapLayout`.
    func bubbleRole(_ role: BubbleRole) -> some View {
        layoutValue(key: BubbleRoleKey.self, value: role)
    }
}

/// Lays a chat transcript out so its bubbles **flow around** a bottom-right
/// exclusion rectangle — the recommendations cluster (0022). SwiftUI's analog of
/// CSS `float: right` + `shape-outside`.
///
/// Bubbles are placed **bottom-up**. A bubble whose row falls in the bottom
/// exclusion band is **narrowed into the left gutter** (`width − exclusion.width`)
/// when that gutter is wide enough to be usable — so chat and recs sit **side by
/// side**; otherwise the band is reserved full-width and the bubble is **pushed
/// above** it. Bubbles above the band get full width. `fullWidth` rows are always
/// placed above the band.
///
/// Each row's own `HStack`/`Spacer` (see `MessageBubble`) handles left/right
/// alignment once we hand it the right *width*, so the layout only decides width and
/// vertical position. **Eager** (sizes every subview) — feed it a bounded set.
struct ChatWrapLayout: Layout {
    /// The bottom-right rectangle to keep clear (the rec cluster, in this layout's
    /// coordinate space, including a small gap).
    var exclusion: CGSize
    var spacing: CGFloat = 8
    /// The scroll viewport height — so short content fills it and bottom-aligns
    /// (latest rows near the input/recs) instead of clinging to the top.
    var minHeight: CGFloat = 0

    /// Below this left-gutter width, don't squeeze a bubble beside the recs — push it
    /// above them instead. Lowered (0022 review) so side-by-side can actually fire for
    /// narrow clusters on a phone; wide clusters (e.g. the reason chips) still push up.
    private func minUsableWidth(_ width: CGFloat) -> CGFloat { max(160, width * 0.42) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let rows = measure(width: width, subviews: subviews)
        return CGSize(width: width, height: max(rows.total, minHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = measure(width: bounds.width, subviews: subviews)
        for r in rows.items {
            // Anchor to the BOTTOM of the bounds so rows sit just above the recs/input.
            let top = bounds.maxY - r.bottomFromBase - r.height
            subviews[r.index].place(
                at: CGPoint(x: bounds.minX, y: top),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: r.width, height: r.height))
        }
    }

    private struct Row { let index: Int; let bottomFromBase: CGFloat; let width: CGFloat; let height: CGFloat }
    private struct Rows { let total: CGFloat; let items: [Row] }

    /// One bottom-up pass: decide each row's width and its distance-from-bottom.
    private func measure(width: CGFloat, subviews: Subviews) -> Rows {
        let gutter = max(0, width - exclusion.width)
        let canSplit = gutter >= minUsableWidth(width)
        let bandHeight = exclusion.height

        var items: [Row] = []
        var yFromBottom: CGFloat = 0
        for i in subviews.indices.reversed() {
            let sub = subviews[i]
            let role = sub[BubbleRoleKey.self]
            // The anchor pins to the very bottom with no footprint and no exclusion —
            // it's the scroll target so the reserved band (and the recs in it) stay
            // visible while the last real message sits just above them.
            if role == .anchor {
                let h = sub.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
                items.append(Row(index: i, bottomFromBase: yFromBottom, width: width, height: h))
                yFromBottom += h          // zero-footprint: no spacing slot
                continue
            }
            // A row can sit *beside* the recs only if it's not full-width and the
            // gutter is usable. Otherwise it must be lifted *above* the band so it
            // never overlaps the recs (full width).
            let canBeside = canSplit && role != .fullWidth
            if !canBeside && yFromBottom < bandHeight { yFromBottom = bandHeight }
            let inBand = canBeside && yFromBottom < bandHeight
            let availWidth = inBand ? gutter : width
            let height = sub.sizeThatFits(ProposedViewSize(width: availWidth, height: nil)).height
            items.append(Row(index: i, bottomFromBase: yFromBottom, width: availWidth, height: height))
            yFromBottom += height + spacing
        }
        return Rows(total: max(0, yFromBottom - spacing), items: items)
    }
}

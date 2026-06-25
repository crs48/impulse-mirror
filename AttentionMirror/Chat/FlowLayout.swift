import SwiftUI

/// A wrapping "flow" layout (0023): places subviews left-to-right and wraps to a
/// new row when the next one won't fit the proposed width — the standard
/// tag-cloud / chip-bundle pattern (Apple's WWDC22 "Compose custom layouts with
/// SwiftUI", session 10056; mirrors the Food Truck sample's `FlowLayout`). Rows
/// are leading-aligned.
///
/// **Eager** — it sizes every subview on every pass — so feed it a bounded set
/// (the recommendation dock caps at ~12 chips). It recomputes the row breaking in
/// both `sizeThatFits` and `placeSubviews` rather than caching, because the
/// proposed width and the final `bounds.width` can differ by a point. A chip wider
/// than the container is clamped to the container width (so it truncates rather
/// than overflowing) — pills must therefore *not* use `.fixedSize(horizontal:)`.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8        // horizontal gap between chips on a row
    var lineSpacing: CGFloat = 8    // vertical gap between rows

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.replacingUnspecifiedDimensions().width
        let rows = rows(maxWidth: maxWidth, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        return CGSize(width: maxWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = rows(maxWidth: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for item in row.items {
                subviews[item.index].place(
                    at: CGPoint(x: x, y: bounds.minY + row.y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
        }
    }

    // MARK: Row breaking

    private struct Item { let index: Int; let size: CGSize }
    private struct Row { var items: [Item] = []; var y: CGFloat = 0; var height: CGFloat = 0 }

    /// One greedy pass: accumulate chips onto a row until the next won't fit, then
    /// wrap. Returns each row's items (with their measured sizes) and its y-offset.
    private func rows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        var x: CGFloat = 0
        for i in subviews.indices {
            let ideal = subviews[i].sizeThatFits(.unspecified)
            // Clamp a pathologically wide chip so it truncates instead of overflowing.
            let size = CGSize(width: min(ideal.width, maxWidth), height: ideal.height)
            if !row.items.isEmpty, x + size.width > maxWidth {       // wrap
                rows.append(row)
                row = Row(y: row.y + row.height + lineSpacing)
                x = 0
            }
            row.items.append(Item(index: i, size: size))
            row.height = max(row.height, size.height)
            x += size.width + spacing
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

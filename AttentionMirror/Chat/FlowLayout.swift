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

/// A flow layout with a **pinned trailing accessory** (0025). The *last* subview is
/// the accessory (the dock's **Open** button); it's always anchored to the
/// bottom-**right**. The remaining subviews (the contextual chips) flow left-to-right
/// and wrap; if the last chip row has room for the accessory, the accessory shares
/// that row — so a single suggestion can sit to the left of Open instead of Open
/// owning a whole row, saving vertical space. Items are vertically centered within
/// their row. Same eager, bounded-input contract as `FlowLayout`.
struct DockFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: maxWidth, height: layout(maxWidth: maxWidth, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = layout(maxWidth: bounds.width, subviews: subviews).frames
        for i in subviews.indices {
            let f = frames[i]
            subviews[i].place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY),
                              anchor: .topLeading, proposal: ProposedViewSize(f.size))
        }
    }

    // MARK: Layout

    private struct RowItem { let index: Int; let size: CGSize }
    private struct Row { var items: [RowItem] = []; var y: CGFloat = 0; var height: CGFloat = 0; var used: CGFloat = 0 }

    private func size(_ subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        return CGSize(width: min(ideal.width, maxWidth), height: ideal.height)
    }

    /// Returns a frame per subview (subview-indexed) and the total height.
    private func layout(maxWidth: CGFloat, subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        guard !subviews.isEmpty else { return ([], 0) }
        let accessory = subviews.count - 1
        var frames = [CGRect](repeating: .zero, count: subviews.count)

        // Flow the chips (everything but the accessory) into greedy rows.
        var rows: [Row] = []
        var row = Row()
        var x: CGFloat = 0
        for i in 0..<accessory {
            let s = size(subviews[i], maxWidth: maxWidth)
            if !row.items.isEmpty, x + s.width > maxWidth {
                row.used = x - spacing
                rows.append(row)
                row = Row(y: row.y + row.height + lineSpacing)
                x = 0
            }
            row.items.append(RowItem(index: i, size: s))
            row.height = max(row.height, s.height)
            x += s.width + spacing
        }
        if !row.items.isEmpty { row.used = x - spacing; rows.append(row) }

        // Decide the accessory's row: share the last chip row if it fits, else a new row.
        let acc = size(subviews[accessory], maxWidth: maxWidth)
        let shares = !rows.isEmpty && rows[rows.count - 1].used + spacing + acc.width <= maxWidth
        let accY: CGFloat
        if shares {
            let r = rows.count - 1
            rows[r].height = max(rows[r].height, acc.height)
            accY = rows[r].y + (rows[r].height - acc.height) / 2
        } else {
            accY = rows.isEmpty ? 0 : rows[rows.count - 1].y + rows[rows.count - 1].height + lineSpacing
        }
        frames[accessory] = CGRect(x: maxWidth - acc.width, y: accY, width: acc.width, height: acc.height)

        // Place chips, vertically centered within their row.
        for r in rows {
            var cx: CGFloat = 0
            for item in r.items {
                let cy = r.y + (r.height - item.size.height) / 2
                frames[item.index] = CGRect(x: cx, y: cy, width: item.size.width, height: item.size.height)
                cx += item.size.width + spacing
            }
        }

        let height = frames.map(\.maxY).max() ?? 0
        return (frames, height)
    }
}

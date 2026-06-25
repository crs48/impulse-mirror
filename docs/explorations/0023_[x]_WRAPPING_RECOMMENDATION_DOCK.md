# Wrapping Recommendation Dock — recs reserve space, chat stays full-width above

## Problem Statement

This is the fourth iteration on the chat/recommendations layout (0018 chat
migration → 0021 glass floating composer → 0022 flow-around). The user still
doesn't like it, and has given a precise new spec:

> "The recommendations are all right above the chat bar and they're kind of
> interleaved with each other. You can have **more than one recommendation on a
> line** instead of them all stacking up against the right side of the screen.
> All the recommendations just get smushed into a **bundle at the bottom**…
> **including the ones that are more fixed**. Some of the recommendations are
> more fixed and they **don't seem to be getting included in the padding above
> the scroll view**, so the content can scroll above there. Move the chat
> messages up above the recommendations. They can still scroll *beneath* the
> recommendations, but **by default they're scrolled above** them and **stay
> above when new recommendations get added**. Keep the recommendations at thumb
> level. The chat messages can **fill the whole width** of the screen but
> they're **not being overlapped** anymore. The **Open Instagram / Open Reddit**
> button is a more permanent fixture, so it should always **consistently be in
> the same place and everything flowing around it**. Go deeper / 60-second
> break are also more fixed, which is okay, but they should **be part of the
> same list of recommendations, so they push the chat messages above them. They
> shouldn't be ignored and have the chat messages render underneath them.**"

Two concrete asks and one bug:

1. **Wrapping bundle.** All recommendation chips wrap into rows (multiple per
   line) packed into a bundle directly above the input bar — not a single
   right-edge vertical stack, not bubbles narrowed to flow around a rectangle.
2. **Everything reserves space.** *Every* chip — the contextual reasons/replies
   **and** the "fixed" ones (Open, Go deeper, breather, Put it down) — must push
   the chat content up. The transcript is full-width and never renders under any
   chip.
3. **The bug.** Today the "fixed" chips render *over* the chat: messages scroll
   underneath them. They are not part of the reserved bottom padding.

## Executive Summary

The bug is **structural, not a tuning problem**. The recommendation cluster
([`ChatSuggestions`](../../AttentionMirror/Chat/ChatComposer.swift)) is attached
as an `.overlay(alignment: .bottomTrailing)` on the chat body
([`ReflectionChatView.swift:83`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
**`.overlay` draws on top and reserves *zero* space.** Across 0021/0022 we
compensated by *measuring* the cluster's size and feeding it back to the
transcript as either bottom padding (0021) or a flow-around exclusion rectangle
(0022). That measurement loop is fragile: the 0022 adversarial review found the
overlay's bottom edge and the layout's reserved band use **different bottom
references (~30 pt mismatch)**, and the side-by-side flow never even fired on a
phone. Every iteration has been patching symptoms of "the recs don't really
reserve space."

The fix is to **stop measuring and stop overlaying**. Put *all* chips inside the
one region that the framework already insets the scroll view around: the
**bottom safe-area bar** (`safeAreaBar` on iOS 26, `safeAreaInset` on iOS 17).
Whatever goes in there *reserves its full height by construction* — the scroll
view's content is automatically pushed above it, and (on iOS 26) content scrolls
**translucently beneath** it with a progressive blur. No `PreferenceKey`, no
exclusion rectangle, no offset math.

Inside that bar, lay the chips out with a small **flow layout** (a custom
`Layout` that wraps left-to-right into rows — the standard "tag cloud" pattern),
with **Open pinned to a consistent bottom-trailing slot** and the contextual
chips flowing in the rows above it. Below the chips, the existing input bar.

The transcript collapses to a **plain full-width `ScrollView` + `LazyVStack`**
with `.defaultScrollAnchor(.bottom)`. We **delete `ChatWrapLayout` entirely**
(the flow-around custom layout, the `BubbleRole` exclusion machinery, the
viewport-height and rec-size preference keys). Net result: the complexity moves
from a transcript-wide exclusion engine to a ~45-line bounded flow layout, and
the overlap bug becomes impossible because nothing overlaps.

```mermaid
flowchart TB
    subgraph Screen
        H[Header]
        T["Transcript — plain full-width ScrollView<br/>LazyVStack of MessageBubble<br/>.defaultScrollAnchor(.bottom)"]
        subgraph BAR["safeAreaBar(.bottom) — RESERVES space"]
            D["RecommendationDock<br/>FlowLayout of chips (wrap to rows)<br/>+ Open pinned bottom-trailing"]
            I[ChatInputBar]
        end
    end
    H --> T --> BAR
    T -. "content scrolls translucently beneath" .-> BAR
    style BAR fill:#1f3a5f,stroke:#4a90d9,color:#fff
    style D fill:#2a4a2a,stroke:#5a9a5a,color:#fff
```

## Current State In The Repository

| File | Role today | Fate in 0023 |
| --- | --- | --- |
| [`ReflectionChatView.swift`](../../AttentionMirror/Chat/ReflectionChatView.swift) | Coordinator. `transcript` uses `ChatWrapLayout`; recs attached as bottom-trailing `.overlay`; input via `.floatingBottomBar`. Measures `inputBarHeight`, `recSize`, `viewportHeight`. | Reworked: transcript → plain `LazyVStack`; dock + input together in one `safeAreaBar`; drop the measurement state. |
| [`ChatComposer.swift`](../../AttentionMirror/Chat/ChatComposer.swift) | `ChatInputBar` (glass field + mic/send) and `ChatSuggestions` (right-edge vertical stack + pinned Open overlay). `InputBarHeightKey`, `SuggestionsSizeKey`. | `ChatInputBar` kept. `ChatSuggestions` → `RecommendationDock` (flow layout). Preference keys removed. |
| [`ChatWrapLayout.swift`](../../AttentionMirror/Chat/ChatWrapLayout.swift) | The 0022 flow-around custom `Layout`: `BubbleRole`, `BubbleRoleKey`, `ChatViewportHeightKey`, exclusion math. | **Deleted.** Replaced by `FlowLayout` (new, much smaller). |
| [`MessageBubble.swift`](../../AttentionMirror/Chat/MessageBubble.swift) | `HStack { Spacer }`-based leading/trailing alignment; `StatsCardBubble`. | **Unchanged** — already self-aligns once given full width. |
| [`GlassControl.swift`](../../AttentionMirror/DesignSystem/GlassControl.swift) | `floatingBottomBar` = `safeAreaBar` (iOS 26) ↔ `safeAreaInset` + `.bar` (≤25); `softBottomScrollEdge`; `GlassControl`/`GlassGroup`. | Reused. The dock rides the same `safeAreaBar` path; the `floatingBottomBar` helper is generalized to host dock + input. |
| [`ChatDirector.swift`](../../AttentionMirror/Chat/ChatDirector.swift) | `ReplyChip` (label/action/symbol/detail/prominent), `ChatAction`. | Unchanged — `RecommendationDock` consumes the same `[ReplyChip]`. |

### Why the current overlay can't satisfy the spec

```mermaid
flowchart LR
    subgraph now["TODAY — .overlay (no reserved space)"]
        direction TB
        sc1["ScrollView content<br/>fills full height"]
        ov1["recs overlay<br/>drawn ON TOP"]
        sc1 -. "messages render<br/>UNDER the recs" .-> ov1
    end
    subgraph fix["0023 — safeAreaBar (reserved space)"]
        direction TB
        sc2["ScrollView content<br/>inset above the bar"]
        bar2["dock + input bar<br/>reserves its height"]
        sc2 --> bar2
    end
    now --> fix
```

The chips computed in
[`ReflectionChatView.chips`](../../AttentionMirror/Chat/ReflectionChatView.swift)
already form exactly the "one list" the user describes — reasons/replies, then
`openChip`, `breatherChip`, `leaveChip` (plus "Go deeper" while `canDeepen`).
They are split apart only at render time, where `ChatSuggestions` pins the Open
chip and stacks the rest. 0023 keeps the single list and changes only the
geometry.

## External Research

> Folded in from the background research pass (SwiftUI flow/wrap layouts; safe
> area reserve-vs-overlay). Citations in **References**.

- **Flow / wrapping layout via the `Layout` protocol (iOS 16+).** The canonical
  way to pack chips into wrapping rows is a custom `Layout`: in `sizeThatFits`
  walk the subviews, greedily place each at `x += size.width + spacing`, wrap to
  a new row (`y += rowHeight + spacing`, `x = 0`) when `x + size.width` exceeds
  the proposed width, and return the accumulated height; `placeSubviews` repeats
  the walk and calls `place(at:)`. The canonical copy-paste source is **Apple's
  Food Truck sample** (`apple/sample-food-truck`, `App/General/FlowLayout.swift`)
  from **WWDC22 "Compose custom layouts with SwiftUI"** (session 10056). It
  deliberately **recomputes the row breaking in both passes and does not cache**
  — the proposal width in `sizeThatFits` and the actual `bounds.width` in
  `placeSubviews` can differ by a point, so caching across them would be wrong;
  our `FlowLayout` follows the same recompute approach. Mature open-source
  drop-ins exist if we'd rather depend than hand-roll: **tevelee/SwiftUI-Flow**
  (`HFlow`/`VFlow`, line/row alignment, Knuth-Plass justification),
  **ksemianov/WrappingHStack** (caches a per-row struct keyed on proposal +
  sizes). For ~10 chips a hand-rolled ~45-line `FlowLayout` is simpler than a
  dependency and keeps the eager cost trivially bounded.
- **`safeAreaInset` vs `safeAreaBar` vs `.overlay`.** `safeAreaInset(edge:.bottom)`
  (iOS 15+) and the iOS 26 `safeAreaBar(edge:.bottom)` both **inset the safe
  area**, so a sibling `ScrollView` lays its content out *above* the bar yet can
  still scroll *underneath* it. `safeAreaBar` additionally renders the iOS 26
  scroll-edge effect (progressive blur) so content reads cleanly as it passes
  beneath. `.overlay` does neither — it composites on top and reserves nothing.
  This is the single most important finding: it is exactly the
  reserve-space-but-scroll-under behavior the user is describing, available for
  free.
- **Dynamic bar height "just works."** Because the inset is driven by the bar's
  own measured height, when more chips wrap to more rows the bar grows, the
  scroll content's bottom inset grows with it, and `.defaultScrollAnchor(.bottom)`
  keeps the latest message pinned just above the bar. No `GeometryReader`/
  `PreferenceKey` round-trip is needed (the source of the 0022 ~30 pt mismatch).
- **Pinning one element in a flow.** Three patterns: (a) the pinned element on
  its **own row** (a trailing `HStack { Spacer(); Open }` below the flow) —
  simplest, perfectly consistent position. A robust variant is to put Open in a
  **second, stacked `safeAreaInset`** *beneath* the chips inset: SwiftUI sums
  stacked insets, so Open's distance from the bottom edge never wobbles as the
  chip rows reflow. (b) A `Layout` that reserves a **corner** and flows the rest
  into the resulting L-shape — truest to "everything flowing around it"; mark
  Open with a custom `LayoutValueKey` (`IsPinnedKey`) the `FlowLayout` reads,
  place the others first, then place Open at the trailing/bottom corner.
  (c) order-based (first/last in the flow) — rejected, because the chip's
  position then drifts with the row count. We use (a) for v1 and document (b) as
  the polish step.
- **Prior art for bottom chip bundles — and our deliberate divergence.** The
  dominant industry pattern is *not* wrapping: iMessage smart replies, Google
  Messages quick replies, and ChatGPT's suggestion chips all use a **single
  horizontally-scrolling row** above the composer. They scroll sideways
  precisely to keep the bar height **fixed** and avoid the content push-up that
  a growing multi-row bundle causes. Our wrapping multi-row dock is a conscious
  trade: it shows **all** recommendations at once (they're distinct,
  equally-weighted choices, not text completions) and is compact for 4–8 chips,
  at the cost of a taller, variable-height bundle. All three apps keep the
  primary affordance (send/compose) in a fixed spot and let suggestions reflow —
  matching "Open stays put, recommendations flow." Thumb-zone reachability maps
  (Steven Hoober) favor primary actions in the bottom ~⅓ of the screen, which is
  where the dock lives; tap targets ≥ 44×44 pt (HIG).
- **Pitfalls.** A `Layout` is **eager** (sizes every subview every pass) — fine
  for ≤~12 chips, not for a transcript (this is *why* 0022's transcript-wide
  `ChatWrapLayout` was a smell). Dynamic Type widens chips → fewer per row →
  taller dock → more content push-up (acceptable and self-correcting via the
  inset); keep `.lineLimit(1)` so chips grow wide, not tall. To animate the
  *collapse* between the multi-row flow (idle) and an Open-only row (field
  focused), wrap both in `AnyLayout` so view identity — and thus the position
  animation — is preserved. Gate chip insert/removal and dock-height changes
  behind `accessibilityReduceMotion`. `safeAreaBar` is iOS 26-only (and, per a
  WWDC26 beta-1 note, can misbehave with pinned scope controls — watch later
  betas); `safeAreaInset` is the iOS 17 fallback and still reserves space (just
  no auto progressive blur).

## Key Findings

1. **The reserved region must *contain* the chips, not be computed from them.**
   Every prior iteration measured the recs and fed the size back. The robust
   design inverts this: the chips live in the safe-area bar, and the inset is a
   consequence. This makes "fixed chips don't push content up" structurally
   impossible.
2. **Full-width chat removes the entire reason `ChatWrapLayout` existed.** Once
   the recs no longer share horizontal space with messages, there's no exclusion
   to flow around. The transcript becomes a stock scroll view; `MessageBubble`
   already self-aligns user/assistant/full-width.
3. **One list, one layout.** The user's mental model — "one list of
   recommendations, Open is just a permanent member" — maps directly to a single
   `FlowLayout` fed the existing `chips` array, with Open singled out only for
   its pinned slot and prominent style.
4. **"Scroll beneath but default above; stay above on new recs"** is precisely
   `safeAreaBar` + `.defaultScrollAnchor(.bottom)`. Nothing custom required.
5. **Complexity goes *down*.** We delete `ChatWrapLayout.swift` (111 lines) and
   the measurement state (`recSize`, `viewportHeight`, `exclusion`, two
   preference keys) and add a ~45-line `FlowLayout` + a thin `RecommendationDock`
   wrapper.

## Options And Tradeoffs

### Where the recommendations live

| Option | Reserves space? | Wrapping? | Complexity | Verdict |
| --- | --- | --- | --- | --- |
| **A. Overlay + measured padding (0021)** | Faked via measurement | No (vertical stack) | Med (preference loop) | Rejected — the bug's origin |
| **B. Flow-around transcript exclusion (0022)** | Faked via exclusion rect | No (bubbles narrow) | High (eager transcript layout, ~30 pt mismatch) | Rejected — user dislikes; review found it broken on phone |
| **C. Chips in `safeAreaBar`/`safeAreaInset` + `FlowLayout`** | **Yes, by construction** | **Yes** | Low | **Recommended** |
| D. Chips in a fixed-height bottom `VStack` sibling, transcript gets manual `.contentMargins(.bottom,)` | Yes, but height is manual/measured | Yes | Med | Fallback if `safeAreaBar` misbehaves; reintroduces a measurement |

### How Open is pinned within the dock

| Sub-option | "Consistent position"? | "Everything flowing around it"? | Complexity | Verdict |
| --- | --- | --- | --- | --- |
| **A1. Open on its own trailing bottom row; chips flow above** | **Yes** (always bottom-right, just above input) | Loosely (chips occupy the rows above) | Low | **Ship first** |
| A2. Open pinned to bottom-trailing **corner** inside one `FlowLayout`; chips flow into the L-shape beside/above it | Yes | **Literally** | Med (corner-aware `Layout`) | v1.1 polish |
| A3. Open as first/last item of a single flow | No (drifts with row count) | Yes | Low | Rejected |

### Hand-rolled `FlowLayout` vs dependency

Hand-roll. The behavior we need (greedy left-to-right wrap, leading alignment,
fixed spacing) is ~45 lines, has no edge cases at ≤12 chips, and avoids adding a
SwiftPM dependency to a project that currently has none in this layer. The named
libraries (SwiftUI-Flow, WrappingHStack) are the fallback if we later need
justified/centered rows or RTL niceties.

## Recommendation

Adopt **Option C + A1**:

1. **`FlowLayout`** — a new ~45-line custom `Layout` in
   `AttentionMirror/Chat/FlowLayout.swift`: greedy wrap into rows, configurable
   `spacing`/`lineSpacing`, leading alignment. Eager but bounded (≤12 chips).
2. **`RecommendationDock`** (replaces `ChatSuggestions` in `ChatComposer.swift`)
   — a `GlassGroup` containing a `VStack(spacing:)` of:
   - `FlowLayout { ForEach(contextualChips) { pill($0) } }` — wraps reasons/
     replies/Go deeper/breather/Put it down into rows.
   - `HStack { Spacer(); openButton }` — Open pinned bottom-trailing, prominent
     glass, just above the input bar. Consistent every turn.
   - While the field is focused (`collapsed`), show only Open (keeps the
     keyboard-up state calm; same rule as today).
3. **One safe-area bar** — generalize `floatingBottomBar` (or add a sibling
   `floatingDock`) so the bottom `safeAreaBar`/`safeAreaInset` content is
   `VStack(spacing: 8) { RecommendationDock(...); ChatInputBar(...) }`. The
   *whole* stack reserves space → every chip pushes the transcript up.
4. **Transcript → plain full-width scroll** — replace `ChatWrapLayout` with
   `LazyVStack(spacing: 8) { ForEach(messages) { MessageBubble($0) } …
   typing/breather }` inside the `ScrollView`, `.padding(.horizontal)`,
   `.defaultScrollAnchor(.bottom)`, `.softBottomScrollEdge()`. Keep a trailing
   zero-height `id("bottom")` only as the `scrollTo` target.
5. **Delete** `ChatWrapLayout.swift`, `BubbleRole`/`BubbleRoleKey`/
   `.bubbleRole(_)`, `ChatViewportHeightKey`, `SuggestionsSizeKey`, and the
   `recSize`/`viewportHeight`/`exclusion` state. Keep `MessageBubble` as-is.
6. **`scrollToEnd`** simplifies to `proxy.scrollTo("bottom", anchor: .bottom)`
   (gated on `reduceMotion`). No anchor-vs-band gymnastics — the reserved region
   is real safe-area inset that `scrollTo` already respects.

This satisfies every clause: wrapping bundle (FlowLayout), all chips reserve
space (safe-area bar), full-width non-overlapped chat (plain scroll + inset),
default-above / scroll-beneath / stay-above-on-new-recs (`safeAreaBar` +
`defaultScrollAnchor(.bottom)`), thumb-level (bottom of screen), Open consistent
(pinned bottom-trailing row).

```mermaid
sequenceDiagram
    participant E as Engine
    participant V as ReflectionChatView
    participant Bar as safeAreaBar(dock+input)
    participant S as ScrollView (transcript)
    E->>V: new turn → more chips
    V->>Bar: chips grow → FlowLayout wraps to +1 row
    Bar->>Bar: bar height increases
    Bar-->>S: bottom safe-area inset increases
    S->>S: content shifts up; defaultScrollAnchor(.bottom) re-pins
    Note over S,Bar: latest message stays just above the dock — never under it
```

## Example Code

### `FlowLayout.swift` (new)

```swift
import SwiftUI

/// A wrapping "flow" layout: places subviews left-to-right and wraps to a new
/// row when the next one won't fit the proposed width — the standard tag-cloud /
/// chip-bundle pattern (Apple, WWDC22 "Compose custom layouts with SwiftUI").
/// **Eager** (sizes every subview); feed it a bounded set (≤~12 chips).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8        // between chips on a row
    var lineSpacing: CGFloat = 8    // between rows

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.replacingUnspecifiedDimensions().width
        let rows = layout(maxWidth: maxWidth, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        return CGSize(width: maxWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = layout(maxWidth: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(
                    at: CGPoint(x: x, y: bounds.minY + row.y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var height: CGFloat = 0 }

    private func layout(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        var x: CGFloat = 0
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if !row.indices.isEmpty, x + size.width > maxWidth {     // wrap
                rows.append(row)
                let nextY = row.y + row.height + lineSpacing
                row = Row(indices: [], y: nextY, height: 0)
                x = 0
            }
            row.indices.append(i)
            row.height = max(row.height, size.height)
            x += size.width + spacing
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
```

### `RecommendationDock` (replaces `ChatSuggestions`)

```swift
/// The bottom recommendation bundle (0023): every chip wraps into rows
/// (`FlowLayout`), with **Open** pinned to a consistent bottom-trailing slot.
/// Hosted inside the bottom `safeAreaBar` (see ReflectionChatView), so the whole
/// dock RESERVES space — chat content rests above it and scrolls translucently
/// beneath. No measurement, no exclusion rectangle.
struct RecommendationDock: View {
    var chips: [ReplyChip]
    var collapsed: Bool                 // field focused → show only Open
    var onChip: (ChatAction) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func isOpen(_ c: ReplyChip) -> Bool {
        if case .proceed = c.action { return true } else { return false }
    }
    private var openChip: ReplyChip? { chips.first(where: isOpen) }
    private var contextual: [ReplyChip] { chips.filter { !isOpen($0) } }

    var body: some View {
        GlassGroup(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                if !collapsed && !contextual.isEmpty {
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(contextual) { pill($0) }
                    }
                }
                if let openChip {                       // pinned bottom-trailing
                    HStack { Spacer(minLength: 0); openButton(openChip) }
                }
            }
            .padding(.horizontal)
            .animation(reduceMotion ? nil : .bouncy, value: chips)
        }
    }
    // pill(_:) / openButton(_:) carried over from ChatSuggestions (glass capsule,
    // .buttonStyle(.glassProminent) white-on-accent for Open).
}
```

### `ReflectionChatView` body + transcript (reworked)

```swift
var body: some View {
    VStack(spacing: 0) {
        header
        Divider()
        transcript
    }
    .background(Color(.systemBackground))
    .floatingBottomBar {                       // safeAreaBar (26) / safeAreaInset (17)
        VStack(spacing: 8) {                   // BOTH reserve space together
            RecommendationDock(chips: chips, collapsed: fieldFocused, onChip: handleChip)
            ChatInputBar(draft: $draft, isRecording: recorder.isRecording,
                         recordHint: …, fieldFocused: $fieldFocused,
                         onSend: send, onHoldStart: startHold, onHoldEnd: endHold)
        }
    }
    .task { await startConversation() }
}

private var transcript: some View {
    ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(spacing: 8) {            // full width, no exclusion
                ForEach(messages, id: \.id) { MessageBubble(message: $0).id($0.id) }
                if thinking { TypingIndicator().id("thinking") }
                if breatherActive { BreatherCard(onEnd: breatherEnded).id("breather") }
                Color.clear.frame(height: 1).id("bottom")   // scrollTo target
            }
            .padding(.horizontal)
        }
        .defaultScrollAnchor(.bottom)
        .softBottomScrollEdge()
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: messages.count) { _, _ in scrollToEnd(proxy) }
        .onChange(of: thinking)       { _, _ in scrollToEnd(proxy) }
        .onChange(of: breatherActive) { _, _ in scrollToEnd(proxy) }
    }
}

private func scrollToEnd(_ proxy: ScrollViewProxy) {
    let go = { proxy.scrollTo("bottom", anchor: .bottom) }
    reduceMotion ? go() : withAnimation(.snappy, go)
}
```

`MessageBubble.role(for:)` no longer needs `BubbleRole`; user/assistant/stats
alignment stays inside `MessageBubble`'s own `HStack`.

## Risks And Open Questions

- **A growing multi-row dock eats viewport — the core trade vs. the industry
  norm.** iMessage/Google/ChatGPT deliberately use a *single horizontally-
  scrolling row* to keep the bar height fixed; our wrapping dock instead shows
  every recommendation at once and grows taller as chips/Dynamic Type grow,
  which is exactly what the user asked for (push the chat up). On a small phone
  with many chips at large text sizes this could eat a lot of the viewport.
  *Mitigation:* cap the contextual flow's height and let it scroll internally
  past N rows (mirrors today's `maxVisible = 5`), keeping Open + input always
  visible. If the height ever feels excessive, the documented fallback is to
  swap the flow for a single `ScrollView(.horizontal)` row (the industry
  pattern) behind the same `safeAreaBar`. Validate on iPhone SE.
- **`safeAreaBar`/`safeAreaInset` self-measures the height** — confirmed: the
  inset equals the bar content's `sizeThatFits` height, so no `PreferenceKey` is
  needed. On iOS 18 we can further refine the re-pin to fire *only* when the
  container shrinks (the bar grows) with `.defaultScrollAnchor(.bottom, for:
  .sizeChanges)`, leaving `.initialOffset` free; iOS 17 uses the single-argument
  `.defaultScrollAnchor(.bottom)`.
- **Keyboard interaction.** With the field focused, the safe-area bar sits above
  the keyboard. Collapsing the dock to just Open while focused (as today) keeps
  it compact. Verify the bar tracks the keyboard and `scrollDismissesKeyboard`
  still works.
- **iOS 17 fallback.** `safeAreaInset` reserves space but gives no progressive
  blur, so messages scrolling beneath the dock need legibility help — reuse the
  `.bar`/material background already in `floatingBottomBar`'s ≤25 branch. Confirm
  content reads cleanly under the dock on 17.
- **`FlowLayout` + animation.** Chips inserting/removing reflow the rows; ensure
  the `.bouncy`/relayout is gated on Reduce Motion (it is, above) and doesn't
  jank when a wrap boundary changes mid-animation.
- **Does "everything flowing around it" want A1 or A2?** A1 (Open own row) ships
  first; if the user means chips literally wrapping *beside* Open, that's the A2
  corner-aware `FlowLayout` follow-up. Cheap to add once A1 is in.
- **Dynamic Type extremes** can make a single chip wider than the screen; chips
  use `.lineLimit(1)` + `.fixedSize(horizontal:)` today, so a very long reason
  label could overflow. *Mitigation:* allow the longest chips to truncate or
  drop `.fixedSize` so they wrap text within a max width.

## Implementation Notes (v1 — shipped)

Implemented on branch `claude/chat-flow-bundle`. One deliberate divergence from
the original recommendation, driven by user feedback after first review:

- **No bar/panel — the chips float *in* the feed.** The recommendation regions
  must not read as a separate panel. So `floatingBottomBar` uses
  **`safeAreaInset`** on *every* iOS version with **no painted bar** (the iOS 26
  `safeAreaBar` paints a bar background; the iOS 17 branch's `.background(.bar)`
  did the same — both removed). The region still **reserves space** (chat
  defaults above), but the only glass is the chips/field themselves, so messages
  scroll **translucently underneath** them (verified on the iOS 26 simulator).
  `softBottomScrollEdge()` keeps content legible under the chips on iOS 26.
- **Cap overflow is bottom-anchored** (not top) so the always-available agency
  chips stay in view at large Dynamic Type; the flow cap stayed a measured
  conditional (a known minor: a rare flicker if an *animated* chip change crosses
  the cap threshold — acceptable vs. the first-frame collapse the alternatives
  introduce).
- Adversarial-review fixes folded in: re-pin transcript on `fieldFocused` change;
  Open button `minimumScaleFactor` (no clip at AX sizes); Reduce-Motion gating of
  the mic scale + waveform pulse; clean VoiceOver label on reason pills; removed
  the dead `ReplyChip.prominent` field.

## Implementation Checklist

- [x] Add `AttentionMirror/Chat/FlowLayout.swift` (custom wrapping `Layout`).
- [x] Replace `ChatSuggestions` with `RecommendationDock` in `ChatComposer.swift`
      (FlowLayout of contextual chips + pinned Open row; carry over `pill`/
      `openButton` glass styling; keep `collapsed` → Open-only rule).
- [x] Rework `ReflectionChatView.body`: host `VStack { RecommendationDock;
      ChatInputBar }` inside the bottom `floatingBottomBar`. Remove the `.overlay`.
- [x] Rework `ReflectionChatView.transcript`: plain `ScrollView` + `LazyVStack`
      of `MessageBubble`, full width, `.defaultScrollAnchor(.bottom)`,
      `.softBottomScrollEdge()`, trailing `id("bottom")`, bottom-aligned to the
      measured viewport.
- [x] Simplify `scrollToEnd` to target `"bottom"`; re-pin on `fieldFocused`.
- [x] Delete `ChatWrapLayout.swift`; remove `BubbleRole`/`BubbleRoleKey`/
      `.bubbleRole(_)`, `ChatViewportHeightKey`, `SuggestionsSizeKey`, `role(for:)`,
      and `recSize`/`exclusion`/`inputBarHeight` state. Ran `xcodegen generate`.
- [x] Cap the contextual flow height + internal (bottom-anchored) scroll past the
      cap (keeps Open + input always visible).
- [x] **No panel** — `floatingBottomBar` reserves space via `safeAreaInset` with no
      bar background, so the glass chips float in the feed (per feedback).
- [x] Build (`xcodebuild … -derivedDataPath /tmp/am-dd build`), install/launch on
      the iOS 26 simulator, screenshot.

## Validation Checklist

- [x] **No overlap by default.** With the longest chip set (reasons + breather +
      Put it down + Open), the last message sits *above* the dock by default —
      nothing renders under any chip until you scroll. (The reported bug.)
      Verified iOS 26 (awaitingReason / conversing).
- [x] **Wrapping.** Multiple chips appear per line; the bundle is packed, not a
      single right-edge column. Verified.
- [x] **Open is consistent.** Open is bottom-trailing, same place every turn.
      Verified across awaitingReason / conversing / focused.
- [x] **No panel + scroll beneath.** The chips float as liquid glass in the feed
      (no bar/panel); scrolling slides history translucently *under* them.
      Verified iOS 26 (built a multi-turn thread and scrolled it under the dock).
- [x] **Stay-above on new recs / collapse.** Dock grows/shrinks with the chip set
      and on focus; the transcript re-pins (`scrollToEnd` on message/​thinking/​
      breather/​`fieldFocused` change) so the latest turn stays above it.
- [x] **Full width.** Assistant/user bubbles use the full width (minus the 44 pt
      opposite gutter from `MessageBubble`), no narrowing. Verified.
- [x] **Thumb level.** All chips are in the bottom third, reachable one-handed.
- [x] **Accessibility (code).** Reduce Motion gates the chip relayout, scroll
      animation, mic scale, and waveform pulse; Reduce Transparency falls back to
      material (`GlassControl`); Open shrinks via `minimumScaleFactor`; reason
      pills carry a clean VoiceOver label. *(Runtime AX pass still worth a manual
      check.)*
- [x] **iOS 17.** Reserve-space behavior holds via `safeAreaInset` (no panel);
      chips render as material capsules (glass is iOS 26-only). Built + run on
      iOS 17.2.

## References

- Apple — [`sample-food-truck/App/General/FlowLayout.swift`](https://github.com/apple/sample-food-truck/blob/main/App/General/FlowLayout.swift):
  the canonical `Layout`-based flow layout (recomputes rows in both passes, no
  cache).
- WWDC22 — [*Compose custom layouts with SwiftUI*](https://developer.apple.com/videos/play/wwdc2022/10056/)
  (session 10056): the `Layout` protocol, `sizeThatFits`/`placeSubviews`,
  `LayoutValueKey`, `AnyLayout`. Apple guide:
  [Composing custom layouts](https://developer.apple.com/documentation/swiftui/composing-custom-layouts-with-swiftui).
- WWDC25 — *Build a SwiftUI app with the new design* / *Meet Liquid Glass*:
  scroll-edge effects, glass button styles. Apple docs —
  [`safeAreaBar(edge:alignment:spacing:content:)`](https://developer.apple.com/documentation/swiftui/view/safeareabar(edge:alignment:spacing:content:)),
  `safeAreaInset(edge:…)`,
  [`defaultScrollAnchor(_:)`](https://developer.apple.com/documentation/swiftui/view/defaultscrollanchor(_:)),
  [`accessibilityReduceMotion`](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducemotion).
- [tevelee/SwiftUI-Flow](https://github.com/tevelee/SwiftUI-Flow)
  (`HFlow`/`VFlow`, Knuth-Plass justification); [ksemianov/WrappingHStack](https://github.com/ksemianov/WrappingHStack)
  (caching `Layout`) — open-source flow layouts (dependency fallback).
- Deep references: [SwiftUI Lab — Layout protocol pt.1](https://swiftui-lab.com/layout-protocol-part-1/)
  / [pt.2](https://swiftui-lab.com/layout-protocol-part-2/); Swift with Majid —
  [custom layout basics](https://swiftwithmajid.com/2022/11/16/building-custom-layout-in-swiftui-basics/)
  & [`LayoutValueKey`](https://swiftwithmajid.com/2022/12/14/building-custom-layout-in-swiftui-layoutvaluekey/);
  [Fatbobman — Mastering Safe Area](https://fatbobman.com/en/posts/safearea/)
  (inset stacking + `ScrollView`); [Use Your Loaf — default scroll anchor](https://useyourloaf.com/blog/swiftui-default-scroll-anchor/).
- Prior art: iMessage smart replies, Google Messages quick replies, ChatGPT
  suggestion chips — all a single horizontally-scrolling row above a fixed
  composer (the height-stable alternative this dock consciously diverges from).
  Thumb-zone reachability: Steven Hoober.
- This repo: [0021 glass floating composer](0021_[_]_GLASS_FLOATING_COMPOSER_UI.md),
  [0022 chat/recommendations flow layout](0022_[_]_CHAT_RECOMMENDATIONS_FLOW_LAYOUT.md)
  (the overlay/flow-around approaches this supersedes).

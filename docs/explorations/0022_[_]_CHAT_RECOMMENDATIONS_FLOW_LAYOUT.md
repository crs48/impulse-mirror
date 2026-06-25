# Attention Mirror — Chat & Recommendations Flow-Around Layout

> **Status:** Exploration. The recommendation feed currently **overlays** the chat
> (bottom-right glass pills floating over the messages), which makes both harder to
> read. Keep the "recs on the right, chat on the left" feel, but make the two
> **know about each other and flow around** one another: when the recs are narrow,
> chat and recs sit **side by side**; when the recs are wide, the chat is **pushed
> up** above them. The recs stay **wedged into the bottom-right**; the chat is
> pushed left or up so the two overlap little or not at all.
>
> Builds on and cross-references:
> [0021 — Floating Liquid-Glass Composer](0021_%5B_%5D_GLASS_FLOATING_COMPOSER_UI.md)
> (the glass composer + the overlay this reworks, and its all-right revision),
> [0019 — Per-App Reason Ranking](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md)
> (what fills the feed),
> [0020 — AI-Guided Introspection](0020_%5B_%5D_AI_GUIDED_INTROSPECTION_AND_SCRIPTED_FLOWS.md)
> (the menu of agency the feed lays out), and
> [0005 — Visual Design](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md)
> (glass = controls, content stays legible).

> **Implemented (v1, this pass):** a custom `ChatWrapLayout` (the SwiftUI `Layout`
> protocol) flows the message bubbles around the recommendations' bottom-right
> **exclusion rectangle**: a row in the bottom band is narrowed into the left gutter
> (**side by side**) when the gutter is usable, else pushed **above** the recs (full
> width) — one `minUsableWidth` threshold yields both. `BubbleRole`
> (leading/trailing/fullWidth/anchor) via a `LayoutValueKey` drives alignment; the
> recs stay a pinned, content-sized overlay measured into the layout
> (`SuggestionsSizeKey`); a zero-footprint **bottom anchor** keeps the reserved band
> (and the recs) on-screen so the latest message rests just above them; the layout
> fills the viewport (`minHeight`) to bottom-align short threads. Hardened against an
> 18-finding adversarial review (side-by-side threshold, breather scroll target,
> Reduce Motion, first-paint flash). Verified in the iOS 26 simulator (await +
> conversing + breather): no overlap; side-by-side fires for narrow clusters; wide
> clusters push up. **Deferred (v2):** the **widest-at-bottom staircase** (roomier
> per-row side-by-side — v1 uses the rectangle bounding box, so half-width recs
> narrow long messages), the lazy/eager tail split (transcript is bounded at 40), and
> a ~30pt overlay/band offset that errs toward extra gap.

## Problem Statement

After 0021's revision, the composer is:

- An **input bar** pinned at the bottom (`ChatInputBar`, a floating glass bar).
- A **recommendation feed** as a bottom-trailing **overlay** (`ChatSuggestions`):
  glass pills stacked going up the right, with **Open** pinned bottom-right.
- The **transcript** is a normal full-width `ScrollView` whose only concession to
  the overlay is a **uniform bottom padding** (`suggestionsHeight + 28`,
  [`ReflectionChatView.swift:125`](../../AttentionMirror/Chat/ReflectionChatView.swift)).

That uniform padding has two problems the user calls out:

1. **It wastes the space *beside* the recs.** The whole chat is pushed up above the
   *entire* rec stack, even though the recs only occupy the **right** side. The
   bottom-left — prime real estate next to the recs — sits empty, and short
   conversations float oddly high.
2. **It still overlaps during scroll.** The recs are an overlay drawn *on top*; when
   you scroll back through history, messages pass **behind** the glass pills. Both
   the message text and the pill labels get hard to read.

The desired behavior — the two feeds **flow around each other**, like text wrapping
a floated image:

- **Narrow recs → side by side.** Chat occupies the bottom-left next to the recs.
- **Wide recs → push up.** When a rec is too wide to leave a usable left gutter, the
  chat is lifted above it (full width) instead of squeezed.
- **Recs wedged bottom-right**, growing upward; wider ones toward the bottom so the
  exclusion forms a clean downward-widening **wedge/staircase** the chat fills around.
- **Minimal overlap** — ideally none; a sliver is acceptable.

The hard part: SwiftUI has **no native float / `shape-outside`**, and the recs are
pinned to the **viewport** while the chat **scrolls** — so a naive content layout
can't see where the recs are. The design has to bridge that.

## Executive Summary

- **Model the recs as a bottom-right *exclusion region* and lay the chat out around
  it with a custom SwiftUI `Layout`.** A `ChatWrapLayout` (the `Layout` protocol,
  iOS 16+) stacks message bubbles bottom-up and, for bubbles that fall in the
  exclusion's vertical band, proposes a **reduced width** (`width − recWidth`) and
  aligns them left of the recs; bubbles above the band get full width. This is the
  SwiftUI-native analog of CSS `float: right` + `shape-outside`.
- **One threshold gives both behaviors the user described.** If the left gutter
  (`width − recWidth`) is **≥ a minimum usable bubble width** → flow bubbles into it
  (**side by side**). If it's narrower than that → reserve the rec's full height as a
  full-width bottom inset (**push the chat up**). Narrow-vs-wide falls out of one
  comparison, per band/row.
- **Keep the recs a pinned overlay; feed the layout their measured size.** The feed
  stays an independent, scrollable, bottom-right overlay (0021/0022) — Open pinned,
  its own scroll. A `PreferenceKey` reports its **width + height** (v2: a per-row
  **width profile**) to `ChatWrapLayout`. Separation of concerns; the chat just
  *avoids* the measured rectangle.
- **Shape the *bottom* of the content; accept a sliver of scroll-time overlap.** The
  exclusion is fixed to the **viewport** but the chat **scrolls**, and a content
  `Layout` can't read scroll offset. Because the transcript is **bottom-anchored**,
  the bottom of the content aligns with the viewport bottom *at rest* — so shaping
  the content's bottom band makes the latest messages flow around the recs exactly
  when it matters. Scrolling back, narrowed bubbles keep their width and may brush
  the pills slightly — the "small amount of overlap" the user is fine with.
- **Order recs widest-at-bottom to form a clean wedge (v2 staircase).** Sorting the
  feed so the **widest pill sits lowest** (nearest Open) makes the exclusion widen
  monotonically downward; the chat then flows into the roomy upper-right and is only
  nudged left/up near the wide base — exactly the "wedge" mental model.
- **Mind the eager-layout cost.** Custom `Layout` is **not lazy** (it sizes all
  subviews), so it can't sit inside `LazyVStack`. A reflection session is short
  (a handful of turns), so laying out the visible tail eagerly is fine; for long
  diary scroll-back, **cap the wrap layout to the last ~12 messages** and let older
  ones use a plain lazy stack above.
- **Net:** chat and recs stop fighting — side by side when there's room, stacked when
  there isn't, recs wedged bottom-right, overlap minimized — with the feed still a
  tidy, independent glass cluster.

## Current State In The Repository

```mermaid
flowchart TD
    RCV["ReflectionChatView.body"] --> VS["VStack: header / transcript"]
    RCV -->|".floatingBottomBar"| IB["ChatInputBar (floating glass)"]
    RCV -->|".overlay(.bottomTrailing)"| CS["ChatSuggestions (pinned recs overlay)"]
    VS --> TR["transcript: ScrollView { LazyVStack(MessageBubble) }"]
    TR -->|"uniform bottom padding<br/>= suggestionsHeight + 28"| Gap["pushes ALL chat above the whole rec stack<br/>(wastes the bottom-left; overlaps on scroll)"]
    CS -->|"SuggestionsHeightKey"| Gap
    style Gap fill:#fff3cd,stroke:#f9a825
```

- **The overlay + uniform padding** — [`ReflectionChatView.swift:81-88`](../../AttentionMirror/Chat/ReflectionChatView.swift)
  overlays `ChatSuggestions` bottom-trailing and lifts it above the measured input
  bar; the transcript ([`:113-134`](../../AttentionMirror/Chat/ReflectionChatView.swift))
  reserves `suggestionsHeight + 28` of **uniform** bottom padding. This is the line
  to replace: uniform padding is what wastes the bottom-left and forces the push-up.
- **The recs feed** — [`ChatSuggestions`](../../AttentionMirror/Chat/ChatComposer.swift)
  is already content-sized on the right (after the touch-routing fix: `fixedSize`
  horizontal so it only occupies the pills' width), Open pinned bottom-right,
  capped + scrollable, and reports `SuggestionsHeightKey`. We add a **width** (and
  later per-row) measurement and keep it as the exclusion source.
- **Bubbles** — [`MessageBubble.swift`](../../AttentionMirror/Chat/MessageBubble.swift):
  user bubbles lean **trailing** (accent), assistant **leading** (neutral), via
  `HStack { Spacer(minLength: 44) }`. The wrap layout must respect this role-based
  alignment when it narrows a bubble in the exclusion band (user bubbles pushed left
  of the recs; assistant bubbles just capped).
- **Measurement plumbing already exists** — `InputBarHeightKey` /
  `SuggestionsHeightKey` ([`ChatComposer.swift:7-16`](../../AttentionMirror/Chat/ChatComposer.swift))
  show the `PreferenceKey` pattern to extend with a width / profile.
- **No custom `Layout`, no exclusion logic exists yet.** Proposed additions:

```
AttentionMirror/
  Chat/
    ChatWrapLayout.swift   # NEW: a Layout that flows bubbles around a bottom-right exclusion
    ChatComposer.swift     # + report rec WIDTH (and v2: per-row width profile); order widest-at-bottom
    ReflectionChatView.swift # transcript uses ChatWrapLayout(exclusion:) instead of uniform bottom padding
    MessageBubble.swift    # expose role (leading/trailing) via a LayoutValueKey for alignment
```

## External Research

> The SwiftUI `Layout` specifics are being enriched by a background research pass;
> the established facts and prior art are below.

### SwiftUI `Layout` protocol (iOS 16+) — confirmed

- A custom `Layout` implements `sizeThatFits(proposal:subviews:cache:)` and
  `placeSubviews(in:proposal:subviews:cache:)`; each `LayoutSubview` exposes
  `sizeThatFits(_:)`, `place(at:anchor:proposal:)`, and a `LayoutValueKey` subscript
  for per-subview metadata. Stored properties on the `Layout` struct (our
  `exclusion` / `minHeight`) drive re-layout when they change; conforming to
  `Animatable` (`AnimatablePair<CGFloat,CGFloat>`) interpolates them for smooth
  reflow (WWDC22 "Compose custom layouts with SwiftUI", session 10056;
  [SwiftUI Lab — Layout protocol](https://swiftui-lab.com/layout-protocol-part-1/),
  [Swift with Majid — LayoutValueKey](https://swiftwithmajid.com/2022/12/14/building-custom-layout-in-swiftui-layoutvaluekey/)).
- **Custom `Layout` is eager** — it sizes all subviews and **can't** be lazy
  (`LazyVStack` is compiler-special); both `sizeThatFits` and `placeSubviews` may run
  multiple times per pass, so a `makeCache`/`updateCache` of subview sizes is the
  perf lever. Fine for our bounded transcript (≤40); the hybrid (lazy history +
  wrap the recent tail) is the scale path. Both methods must agree on the width they
  compute from.
- **Scroll vs. viewport:** a content `Layout` can't read scroll offset. We use the
  bottom-anchored "Option A" (shape the content bottom, which coincides with the
  viewport bottom at rest); `onScrollGeometryChange` (iOS 18) could drive a
  scroll-aware exclusion but re-lays-out every frame — not worth it here.

### The float / `shape-outside` analog

- The web solves this with `float: right` + **`shape-outside`** / `shape-margin`:
  inline content wraps around the contour of a floated element. SwiftUI has no
  equivalent; the custom `Layout` exclusion is the closest native pattern.
- **TextKit `exclusionPaths`** (`NSTextContainer.exclusionPaths` /
  `UITextView.textContainer`) wraps *text* around arbitrary paths — but only text in
  one text view, not a stack of independent bubble views, so it doesn't fit a chat
  transcript of separate bubbles.

### Scroll vs. viewport

- A content `Layout` cannot see the scroll offset. iOS 17/18 add
  `onScrollGeometryChange` / `scrollPosition` / coordinate-space readers to observe
  scrolling, but recomputing the exclusion on every frame is costly and jittery.
  The pragmatic answer is to shape the **bottom of the content** (which coincides
  with the viewport bottom under `.defaultScrollAnchor(.bottom)`) and tolerate minor
  overlap during scroll-back.

### Prior art in chat/compose UIs

- Messages, ChatGPT, etc. **don't** flow messages around suggestion chips — chips
  reserve a full-width band or overlay. Our "wedge the recs bottom-right and wrap
  the chat" is unusual; the closest references are **magazine/editorial text-wrap**
  and **CSS float**, not chat apps. That's a differentiator, but also means little
  off-the-shelf guidance — hence a custom `Layout`.

## Key Findings

1. **Uniform bottom padding is the root issue.** It treats the right-only recs as a
   full-width band. Replacing it with an **exclusion-aware layout** is the fix.
2. **A custom `Layout` is the native float.** `ChatWrapLayout` reserving a
   bottom-right rectangle gives true flow-around; nothing else in SwiftUI does.
3. **One threshold = narrow/wide behavior.** `width − recWidth ≥ minUsable` →
   side-by-side; else push-up. No modes to manage.
4. **Keep recs an overlay; pass their size in.** Clean separation; reuse the
   existing `PreferenceKey` plumbing (add width / a row profile).
5. **Shape the bottom; accept a sliver.** Bottom-anchoring makes content-bottom ≈
   viewport-bottom at rest, so the latest turn flows correctly; scroll-back overlap
   is the acceptable trade.
6. **Widest-at-bottom ordering makes the wedge.** A monotonic staircase maximizes
   the chat's flow-in area and matches the user's picture.
7. **Eager layout ⇒ cap it.** Wrap only the recent tail; lazy-stack the rest.

## Options And Tradeoffs

### A. How the chat avoids the recs

```mermaid
flowchart TD
    Q{How does the chat flow around the recs?}
    Q --> L["Custom Layout exclusion (ChatWrapLayout)"]
    Q --> B["Binary switch: side-by-side gutter OR bottom padding"]
    Q --> H["Heuristic: trailing-pad the last K messages"]
    Q --> O["Keep overlay (status quo)"]
    L --> L1["+ true flow-around, one threshold, wedge-capable<br/>- custom Layout, eager (cap it)"]
    B --> B1["+ simple<br/>- full-height gutter wastes top-right; abrupt mode flip"]
    H --> H1["+ no custom Layout<br/>- approximate; wrong when bubbles are tall/short"]
    O --> O1["- the thing the user dislikes (overlap)"]
    L -. recommend .-> R[Recommended]
    style R fill:#d6f5d6,stroke:#2e7d32
```

| Option | True flow-around | Complexity | Verdict |
|---|---|---|---|
| **Custom `Layout` exclusion** | ✅ | med (one file) | **recommend** |
| Binary side-by-side / stacked | ⚠️ partial | low | abrupt; wastes top-right |
| Per-message heuristic padding | ⚠️ rough | low | fragile with variable heights |
| Keep overlay | ❌ | none | rejected by the ask |

### B. Exclusion shape

| Option | Fidelity | Effort | Verdict |
|---|---|---|---|
| **Rectangle (widest rec × height)** | good | low | **v1** |
| **Staircase (per-row width profile)** + widest-at-bottom ordering | best (the wedge) | med | **v2** |

### C. Scroll handling

| Option | Smoothness | Effort | Verdict |
|---|---|---|---|
| **Shape content bottom; tolerate scroll-back sliver** | good | low | **recommend** |
| Recompute from live scroll geometry | jittery, costly | high | avoid |

### D. Lazy vs. eager

| Option | Long history | Verdict |
|---|---|---|
| **Wrap the last ~12; lazy-stack older above** | ✅ | **recommend** |
| Wrap everything (eager) | ok for short sessions, heavy for 40+ | acceptable fallback |

## Recommendation

**Replace the transcript's uniform bottom padding with a `ChatWrapLayout` that
flows the message bubbles around a measured bottom-right exclusion rectangle (the
rec cluster). Use one threshold — if the left gutter is wide enough, lay the
bottom-band bubbles beside the recs (side by side); otherwise reserve the rec's
full height and push the chat up. Keep the recs a pinned, independently-scrolling
overlay and feed the layout their size via a `PreferenceKey`. Ship the rectangle
exclusion first; add the widest-at-bottom staircase wedge as v2.**

```
   ┌───────────────────────────────────────────┐
   │  assistant: full-width message …            │   ← above the band: full width
   │  user: full-width message …                 │
   │                                             │
   │  assistant: narrowed │   ╭───────────────╮  │   ← in the band: chat flows
   │  to the left of recs │   │  60s breather │  │     LEFT of the recs (side by side)
   │                      │   ╰───────────────╯  │
   │  user: pushed left   │   ╭───────────────╮  │
   │  of the recs ▕       │   │  Go deeper    │  │
   │                      │   ╰───────────────╯  │
   │                          ╭───────────────╮  │   ← widest rec at the bottom (wedge)
   │                          │ ▸ Open Insta  │  │
   │  ╭────────────────────────────╮ ╭──╮ ╭──╮  │   ← input bar (unchanged)
   │  │  Write your reason…        │ │🎤│ │⬆ │  │
   └───────────────────────────────────────────┘
        wide rec ⇒ that row pushes chat fully above it instead of squeezing
```

Concretely:

1. **Measure the exclusion.** Extend `ChatSuggestions` to report its **width** (and
   v2: a per-row width array) alongside `SuggestionsHeightKey`. Keep it the pinned
   bottom-right overlay (Open pinned, own scroll).
2. **`ChatWrapLayout(exclusionWidth:exclusionHeight:spacing:minUsableWidth:)`** — a
   `Layout` that stacks bubbles bottom-up. For a bubble whose vertical span lies in
   the bottom exclusion band: if `containerWidth − exclusionWidth ≥ minUsableWidth`,
   propose that reduced width and place it leading (assistant) / trailing-against-the-
   gutter (user); else treat the band as full-width reserved space (push the bubble
   above). Bubbles above the band: full width.
3. **Role-aware placement.** Expose each bubble's leading/trailing role via a
   `LayoutValueKey` so the layout aligns narrowed bubbles correctly (and so user
   bubbles end at the gutter, not under the recs).
4. **Bottom-anchored, capped.** Keep `.defaultScrollAnchor(.bottom)`; wrap the last
   ~12 messages, lazy-stack older ones above (eager-layout guard).
5. **v2 wedge.** Order rec pills **widest-at-bottom**; feed the per-row profile so
   the chat flows into the roomy upper-right and is only nudged near the wide base.
6. **Fallbacks.** No iOS-version gate needed (`Layout` is 16+, below our 17 floor);
   Reduce Motion → no animated relayout when the exclusion changes.

### Narrow vs. wide — one decision per band

```mermaid
flowchart TD
    Bubble["a bubble in the bottom exclusion band"] --> Calc["leftGutter = width − recWidth(atThisRow)"]
    Calc --> T{"leftGutter ≥ minUsableWidth ?"}
    T -->|yes| Side["place bubble in the gutter (side by side), narrowed + role-aligned"]
    T -->|no| Up["reserve full-width row height (push bubble above the recs)"]
    style Side fill:#d6f5d6,stroke:#2e7d32
    style Up fill:#dbeafe,stroke:#2563eb
```

### Data flow

```mermaid
sequenceDiagram
    participant Recs as ChatSuggestions (overlay)
    participant Pref as PreferenceKey (size / row profile)
    participant View as ReflectionChatView
    participant Layout as ChatWrapLayout
    Recs->>Pref: report width + height (+ row widths, v2)
    Pref->>View: onPreferenceChange → exclusion size
    View->>Layout: ChatWrapLayout(exclusion…) { MessageBubble… }
    Layout->>Layout: per bubble — in band? gutter wide enough? → narrow / push up / full
    Note over Recs,Layout: recs stay a pinned, independently-scrolling overlay
```

## Example Code

> Illustrative, not compile-checked. iOS 17+. Simplified rectangle exclusion (v1).

**A role key + the wrap layout:**

```swift
enum BubbleRole { case leading, trailing }
struct BubbleRoleKey: LayoutValueKey { static let defaultValue: BubbleRole = .leading }
extension View { func bubbleRole(_ r: BubbleRole) -> some View { layoutValue(key: BubbleRoleKey.self, value: r) } }

/// Stacks bubbles top→bottom but reserves a bottom-right rectangle (the rec cluster)
/// and flows bubbles around it: narrowed into the left gutter when it's usable, else
/// pushed above the exclusion. Eager — feed it a bounded set (the recent tail).
struct ChatWrapLayout: Layout {
    var exclusion: CGSize          // bottom-right rect to avoid (rec cluster)
    var spacing: CGFloat = 8
    var minUsableWidth: CGFloat = 220   // below this, push up instead of squeezing

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        return CGSize(width: width, height: totalHeight(width: width, subviews: subviews))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        let bandTop = bounds.maxY - exclusion.height      // exclusion occupies [bandTop, maxY]
        let gutter = width - exclusion.width
        let canSplit = gutter >= minUsableWidth
        var y = bounds.maxY                                // place bottom-up
        for sub in subviews.reversed() {
            let inBand = (y - 1) > bandTop
            let availWidth = (inBand && canSplit) ? gutter : width
            let size = sub.sizeThatFits(.init(width: availWidth, height: nil))
            y -= size.height
            let role = sub[BubbleRoleKey.self]
            // leading bubbles hug the left; trailing bubbles end at the gutter (left of recs).
            let x = role == .leading ? bounds.minX
                  : (inBand && canSplit ? bounds.minX + gutter - size.width : bounds.maxX - size.width)
            sub.place(at: CGPoint(x: x, y: y), proposal: .init(width: availWidth, height: size.height))
            y -= spacing
        }
    }
    // totalHeight(...) sums sized heights with the same in-band width logic.
}
```

**Wiring it into the transcript (replacing the uniform padding):**

```swift
ScrollView {
    ChatWrapLayout(exclusion: CGSize(width: recWidth, height: recHeight)) {
        ForEach(messages.suffix(12), id: \.id) { m in
            MessageBubble(message: m).bubbleRole(m.role == ChatRole.user ? .trailing : .leading)
        }
    }
    .padding(.horizontal)
}
.defaultScrollAnchor(.bottom)
.onPreferenceChange(SuggestionsSizeKey.self) { recWidth = $0.width; recHeight = $0.height }
// (older messages, if any, in a normal lazy stack above this block)
```

## Risks And Open Questions

- **Scroll-time overlap (top risk, acknowledged).** The exclusion is viewport-fixed
  but content scrolls. **Mitigation:** shape the content bottom (aligns at rest);
  accept the user's "small amount of overlap" when scrolling back; optionally fade
  pills slightly while actively scrolling.
- **Eager `Layout` vs. long history.** **Mitigation:** wrap only the recent tail
  (~12); lazy-stack older messages above; profile with a 40-message diary.
- **Variable bubble heights crossing the band edge.** A tall bubble straddling
  `bandTop`. **Mitigation:** decide by the bubble's *bottom* (or majority) position;
  keep it simple (a one-row sliver of imperfection is fine).
- **User (trailing) bubbles vs. recs.** Both want the right. **Mitigation:**
  role-aware placement ends user bubbles at the gutter; if the gutter's too small,
  push up.
- **Relayout jank when the rec set changes** (turns change the feed each step).
  **Mitigation:** animate with the existing `.bouncy`; honor Reduce Motion; debounce
  the measured size.
- **Readability when squeezed.** A 55%-width bubble beside recs can get tall.
  **Mitigation:** the `minUsableWidth` threshold; tune it; prefer push-up when in
  doubt.
- **Open — keep recs as an overlay, or fold both into one parent `Layout`?** Lean
  overlay (independent feed scroll, Open pinned, separation); revisit if the seam
  causes measurement lag.
- **Open — staircase profile vs. rectangle:** is the wedge worth the per-row
  measurement? Ship rectangle; add the wedge if the rectangle feels boxy.
- **Open — should very long single-line pills (full-width) just force push-up for
  their row?** Likely yes — that's the wide-rec case by construction.

## Implementation Checklist

- [x] Report the rec cluster's **width + height** (`SuggestionsSizeKey`); keep
      `ChatSuggestions` the pinned bottom-right overlay (content-sized so the measure
      is accurate).
- [x] Add `BubbleRole` + `BubbleRoleKey` (`LayoutValueKey`); tag each row
      leading/trailing/fullWidth (+ a bottom `anchor`).
- [x] Implement `ChatWrapLayout` (rectangle exclusion): bottom-up placement, in-band
      reduced width, push-up when `gutter < minUsableWidth`, full width above; with a
      `minHeight` (viewport) so short threads bottom-align; matching `sizeThatFits`.
- [~] Swap the uniform bottom padding for `ChatWrapLayout(exclusion:)`. _Wraps the
      whole (bounded ≤40) transcript eagerly; the lazy-history + tail split is the
      documented scale path, not yet needed._
- [x] Tune `minUsableWidth` (max(160, width*0.42)) so side-by-side fires for narrow
      clusters; input-bar clearance preserved (overlay lift + bottom anchor).
- [ ] **v2:** order rec pills **widest-at-bottom**; report a per-row width profile;
      make `ChatWrapLayout` consume the staircase (`recWidth(atRow)`) for roomier,
      per-row side-by-side. _Deferred._
- [x] Reduce Motion: animation/scroll/relayout gated on `accessibilityReduceMotion`.

## Validation Checklist

- [x] **Narrow recs:** the latest messages sit **beside** the recs (side by side).
      _Verified in-sim (conversing): the reflection flows into the left gutter._
- [x] **Wide recs (reason chips):** the row **pushes the chat up** above the recs
      instead of squeezing. _Verified (awaitingReason)._
- [x] **At rest, no overlap:** the latest turn and the recs don't cover each other.
      _Verified (await: msg ends y≈429 vs recs y≈558; conversing: y≈588 vs y≈608)._
- [~] **Scroll-back:** narrowed bubbles keep their width when scrolled up — at most a
      small sliver (the documented Option-A trade); nothing is permanently hidden.
- [x] Recs stay **wedged bottom-right**, Open pinned; feed scrolls independently, chat
      scrolls on the left (0022 touch routing intact).
- [x] **Breather:** the inline breather card sits **above** the recs (no overlap).
      _Verified (card y[273-530] vs recs y[558+])._
- [ ] **v2 wedge:** widest pill lowest; chat fills the roomy upper-right. _Deferred._
- [~] Long diary history (40) — eager wrap of ≤40 is fine; the lazy/tail split is the
      documented scale path (not runtime-stress-tested beyond 40).
- [x] User (trailing) bubbles never render under the recs; assistant bubbles narrow
      via the gutter width + their own `HStack`/`Spacer`.
- [x] Reduce Motion: animation/scroll/relayout gated. _Code-verified._
- [x] No regressions to actions/logging/deep-link vs. 0018–0021 (presentation-only).

## References

- SwiftUI layout: [Apple — `Layout`](https://developer.apple.com/documentation/swiftui/layout) ·
  [`LayoutValueKey`](https://developer.apple.com/documentation/swiftui/layoutvaluekey) ·
  [WWDC22 — Compose custom layouts with SwiftUI (10056)](https://developer.apple.com/videos/play/wwdc2022/10056/) ·
  [SwiftUI Lab — Layout protocol](https://swiftui-lab.com/layout-protocol-part-1/) ·
  [Swift with Majid — LayoutValueKey](https://swiftwithmajid.com/2022/12/14/building-custom-layout-in-swiftui-layoutvaluekey/) ·
  [Caching](https://swiftwithmajid.com/2022/11/29/building-custom-layout-in-swiftui-caching/)
- Float / text-wrap analog: [MDN — `shape-outside`](https://developer.mozilla.org/en-US/docs/Web/CSS/shape-outside) ·
  [Apple — `NSTextContainer.exclusionPaths`](https://developer.apple.com/documentation/uikit/nstextcontainer/exclusionpaths)
- Scroll / eager-layout: [Apple — `onScrollGeometryChange`](https://developer.apple.com/documentation/swiftui/view/onscrollgeometrychange(for:of:action:)) ·
  [Fatbobman — lazy containers](https://fatbobman.com/en/posts/tips-and-considerations-for-using-lazy-containers-in-swiftui/) ·
  [Stream — SwiftUI message list](https://getstream.io/blog/build-message-list-swiftui/)
- Internal: [0021 — Glass Composer](0021_%5B_%5D_GLASS_FLOATING_COMPOSER_UI.md) ·
  [0019 — Per-App Reason Ranking](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md) ·
  [0020 — AI-Guided Introspection](0020_%5B_%5D_AI_GUIDED_INTROSPECTION_AND_SCRIPTED_FLOWS.md) ·
  [0005 — Visual Design](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md)
</content>

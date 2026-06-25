# Attention Mirror — A Floating Liquid-Glass Composer

> **Status:** Exploration. Restyle the chat composer (0018) into a **floating
> Liquid-Glass cluster**: the chat bar (text field + mic + send) becomes glass and
> *hovers* over the transcript, which scrolls translucently underneath it; the
> auto-suggestion buttons lose their chrome and **stack vertically on the right**
> above the bar; and the **Open <app>** button is pinned in one always-visible,
> easily-reachable spot. iOS 26 gets real Liquid Glass; older devices fall back to
> materials.
>
> Builds on and cross-references:
> [0005 — Visual Design: Liquid Glass & the Data Aesthetic](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md)
> (the **glass = functional layer, never content** rule; the `GlassControl`
> abstraction; Reduce-Transparency discipline),
> [0018 — Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md)
> (the `ChatComposer` this restyles),
> [0019 — Per-App Reason Ranking](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md)
> (the ranked suggestions that fill the stack), and
> [0020 — AI-Guided Introspection](0020_%5B_%5D_AI_GUIDED_INTROSPECTION_AND_SCRIPTED_FLOWS.md)
> (the menu of agency — Open / Go deeper / breather / Put it down — that the cluster lays out).

> **Implemented (this pass):** `ChatComposer` rewritten as a `GlassEffectContainer`
> (`GlassGroup`) cluster — a right-aligned, capped+scrollable vertical stack of bare
> glass suggestions (reasons / replies / Go deeper), the **secondary actions
> (breather, Put it down) pinned** always-visible beneath them, **Open** pinned
> bottom-leading as a tinted/prominent glass button, and a glass text field + glass
> mic/send. The bar **floats** via `safeAreaBar` (iOS 26) with the transcript
> scrolling under a soft scroll-edge effect (`safeAreaInset` + material below 26).
> `GlassControl` gained `tint` + `interactive` knobs; new `GlassGroup`,
> `floatingBottomBar`, and `softBottomScrollEdge` helpers — all iOS-26-guarded with
> material fallbacks and Reduce-Transparency aware. Verified in the iOS 26 simulator
> (awaitingReason + conversing). **Deferred:** `glassEffectID` shape-morphing (v1
> uses a `.bouncy` set animation), the per-app tint, and on-device tuning of the
> container `spacing` / scroll cap.
>
> **Revised (follow-up):** the split layout (Open bottom-leading / suggestions on
> the right) was dropped in favor of an **all-right overlay**: the composer now
> splits into `ChatInputBar` (the floating bottom bar) and `ChatSuggestions` (a
> bottom-trailing **overlay** that floats *over* the conversation). **Open** is
> pinned **bottom-right** just above the input; every other suggestion stacks
> **going up** the right side and overlaps the chat (Liquid Glass provides the
> separation — no gradient). Pills are single-line and size to content (up to full
> width). The overlay is lifted above the input via a measured `InputBarHeightKey`.

## Problem Statement

Today the composer
([`ChatComposer.swift`](../../AttentionMirror/Chat/ChatComposer.swift)) is a
**`.bar`-backed `VStack`**: a single **horizontal scroll row** of suggestion chips
on top, then the input row (text field + a mic/send button). The chips are glass
pills (via `GlassControl`), but they sit on an opaque bar that visually walls the
composer off from the conversation.

The desired redesign:

1. **The chat bar becomes Liquid Glass and floats.** The text field, mic, and send
   are glass; the bar *hovers* over the transcript, and the chat messages **scroll
   translucently underneath** it — no opaque chrome.
2. **Suggestions lose their chrome and stack vertically on the right**, above the
   bar — each a bare Liquid-Glass button, no surrounding container.
3. **The Open <app> button is pinned in one consistent, always-easily-reachable
   location** — either the **bottom-most** button of the cluster or a button on the
   **left**. It must never move and never be crowded out by the suggestions.

Three things make this more than a coat of paint:

- **It's a *system* of glass, not isolated blurs.** A field, two round buttons, and
  a stack of pills each with their own `.glassEffect` would produce overlapping,
  doubled blurs. iOS 26's `GlassEffectContainer` exists precisely to make adjacent
  glass elements sample and blend as one — using it (or not) is the difference
  between "Apple-native" and "muddy."
- **Glass over scrolling text fights legibility.** 0005's hard rule is *glass
  frames controls, it never backs content*. A floating glass bar is fine; but the
  text *scrolling under it* must stay readable, which is what iOS 26's **scroll-edge
  effect** is for. Get this wrong and the conversation turns to mush behind the bar.
- **The suggestion count is variable and sometimes large.** The menu of agency
  ranges from ~3 (a couple of AI replies) to ~9 (six ranked reasons + Open +
  breather + Put it down). A naïve vertical stack would tower off-screen. The layout
  has to cap/scroll gracefully while keeping **Open** rock-solid in place.

## Executive Summary

- **Wrap the whole composer in one `GlassEffectContainer`.** The input field, the
  mic/send button, the suggestion pills, and the Open button all get `.glassEffect`
  *inside* a single container so they read as one cohesive glass system that blends
  where they're close and separates where they're not — instead of N stacked
  blurs. This is the single most important API choice here.
- **Float the bar; let the transcript scroll under it.** Drop the composer's opaque
  `.background(.bar)`; host it in `.safeAreaInset(edge: .bottom)` with a glass
  background, and let the `ScrollView` extend behind it. iOS 26's **scroll-edge
  effect** keeps the messages legible as they pass under the glass; below 26 we keep
  a soft material so text never collides with controls.
- **Suggestions: a right-aligned vertical stack of bare glass buttons**, capped to a
  comfortable height (≈3–4 visible) and scrollable beyond — 0019's ranking already
  puts the most relevant first, and typing covers the long tail. No chrome around
  them; each is a `.buttonStyle(.glass)` pill that morphs in/out (`glassEffectID` +
  `@Namespace`) as the menu of agency changes each turn.
- **Open is pinned, prominent, and consistent.** Make it the one **`.glassProminent`
  (tinted)** button, anchored **bottom-leading** — opposite the right-stacked
  suggestions, on the same band just above the input bar. It never moves, is always
  one thumb-tap away, and is visually distinct from the reflective suggestions.
  (Bottom-of-the-right-stack is the documented alternative.)
- **Mic & send become glass too**, as circular glass buttons in the input row;
  send replaces mic when there's a draft (unchanged behavior, glass styling).
- **Everything degrades cleanly.** Extend the `GlassControl` philosophy:
  `if #available(iOS 26)` → real glass + container + scroll-edge effect; else
  `.regularMaterial` pills and a soft bar. Honor `accessibilityReduceTransparency`
  (solid surfaces) and `reduceMotion` (no morph). 0005's test stands: *if it breaks
  with Reduce Transparency on, it was decoration, not Liquid Glass.*
- **No data on glass.** The message bubbles and the stats-card sparkline stay on
  opaque/material surfaces (0005); only the *controls* are glass. The bubbles
  scrolling *under* the glass bar is fine — they're not rendered *on* it.

## Current State In The Repository

```mermaid
flowchart TD
    RCV["ReflectionChatView"] -->|".safeAreaInset(.bottom)"| CC["ChatComposer"]
    RCV -->|transcript| SV["ScrollView + LazyVStack (messages)"]
    CC --> Bar["VStack .background(.bar)  ← opaque chrome (to remove)"]
    Bar --> Row["chipRow: horizontal ScrollView of GlassControl pills  ← to verticalize"]
    Bar --> Input["inputRow: TextField + mic/send (accent fill, not glass)  ← to glassify"]
    GC["GlassControl (glassEffect ↔ material)"] -.->|wraps each chip| Row
    style Bar fill:#fff3cd,stroke:#f9a825
    style Row fill:#fff3cd,stroke:#f9a825
    style Input fill:#fff3cd,stroke:#f9a825
```

- **`ChatComposer.swift`** ([file](../../AttentionMirror/Chat/ChatComposer.swift))
  — the target. `body` is a `VStack { chipRow; inputRow }.background(.bar)`.
  `chipRow` is a **horizontal** `ScrollView` of `GlassControl(shape: Capsule())`
  pills. `inputRow` is the `TextField` + a `trailing` mic/send button whose
  background is a **solid accent `Circle()`** (not glass). The mic uses a
  `DragGesture` for press-and-hold; send appears when `!draftIsEmpty`.
- **`GlassControl.swift`** ([file](../../AttentionMirror/DesignSystem/GlassControl.swift))
  — already the right seam: `content().glassEffect(.regular.interactive(), in: shape)`
  on iOS 26 (+ `!reduceTransparency`), else `.regularMaterial`. It wraps **one**
  control; the redesign also needs a **container** concept for the whole cluster.
- **`ReflectionChatView.swift`** ([file](../../AttentionMirror/Chat/ReflectionChatView.swift))
  — hosts the composer via `.safeAreaInset(edge: .bottom) { ChatComposer(...) }`,
  and owns the `chips: [ReplyChip]` (the menu of agency) + the transcript
  `ScrollView { LazyVStack … }.defaultScrollAnchor(.bottom)`. The `ReplyChip`
  carries `prominent` (used today only for label weight/color) — the seam for the
  pinned **Open** styling. The transcript currently sits *above* the opaque bar;
  the redesign extends it *under* a translucent one.
- **`ReplyChip` / `ChatAction`** (in [`ChatDirector.swift`](../../AttentionMirror/Chat/ChatDirector.swift))
  — `prominent` flags Open; `.proceed` is Open, `.reason`/`.reply` are suggestions,
  `.breather`/`.introspect`/`.leave` are the other actions. The view can split these
  into "the Open button" vs "the suggestion stack" for the new layout.
- **0005 + `MirrorView` / `ReflectionView`** already use `glassEffect` / `GlassControl`,
  so the project compiles glass paths against the iOS 26 SDK — the redesign extends
  an established pattern, it doesn't introduce the dependency.

No `GlassEffectContainer`, vertical suggestion stack, floating (chrome-less) bar, or
glass input field exists yet. Proposed shape (mostly a `ChatComposer` rewrite):

```
AttentionMirror/
  Chat/
    ChatComposer.swift     # REWRITE: GlassEffectContainer { suggestion VStack (right) + Open (pinned) + glass input row }
    ReflectionChatView.swift  # CHANGED: transcript scrolls under; pass Open + suggestions split; scroll-edge effect
  DesignSystem/
    GlassControl.swift     # + a container/group helper + a glass button style + a scroll-edge-effect modifier (26-guarded)
```

## External Research

> The exact iOS 26 Liquid Glass API surface is being enriched by a background
> research pass; the established facts are below.

### Liquid Glass APIs (iOS 26, WWDC 2025)

- **`glassEffect(_:in:)`** applies Liquid Glass to a view, clipped to a shape
  (default `Capsule`). The `Glass` value supports `.regular` / `.clear`, `.tint(_)`,
  and `.interactive()` (light/refraction reacts to touch) — the repo already uses
  `.regular.interactive()`.
- **`GlassEffectContainer`** groups multiple glass elements so they **sample the
  same background and blend** (and can morph between each other) rather than
  rendering as independent overlapping blurs; a `spacing:` controls when nearby
  elements merge. **Essential** for a composer made of several glass pieces.
- **Glass button styles**: `.buttonStyle(.glass)` and `.buttonStyle(.glassProminent)`
  give standard interactive glass buttons; prominent/tinted is the idiom for a
  primary action (our pinned **Open**).
- **Morphing**: `glassEffectID(_:in:)` + `@Namespace` (with `glassEffectUnion`)
  animate glass elements merging/splitting as a set changes — exactly the menu of
  agency mutating turn to turn. 0005 already earmarked `glassEffectID` for the
  "sit with it" morph.
- **Floating bars — `safeAreaBar` is the key API.** iOS 26 adds
  **`safeAreaBar(edge:alignment:spacing:content:)`** specifically for floating bars:
  unlike `safeAreaInset`, it **automatically adds the progressive scroll-edge blur**
  where content scrolls under the bar. (This is exactly what we want; we use it,
  with `safeAreaInset` + a `.bar` material as the ≤25 fallback.) Pair it with
  **`scrollEdgeEffectStyle(_:for:)`** on the `ScrollView` — `.soft` (diffuse, good
  for chat) / `.hard` / `.automatic` — to tune the fade. System toolbars/tab bars
  float as glass automatically on recompile; `tabBarMinimizeBehavior(.onScrollDown)`
  hides them on scroll ([Apple — safeAreaBar](https://developer.apple.com/documentation/swiftui/view/safeareabar(edge:alignment:spacing:content:)),
  [Apple — scrollEdgeEffectStyle](https://developer.apple.com/documentation/swiftui/view/scrolledgeeffectstyle(_:for:))).
- **`Glass` variants matter.** `.regular` for controls (what we use); **`.clear`
  must NOT be used over scrolling text** (its lensing warps characters);
  **`.identity`** is the clean token to disable glass under Reduce Transparency
  without changing layout. Tint sparingly — only the primary (Open) button.
- **Legibility & a11y**: glass auto-adapts to Reduce Transparency (frostier),
  Increase Contrast (borders), and Reduce Motion (cross-fade instead of morph) — but
  Apple is explicit that **controls** get glass, **not** content areas (so chat
  bubbles stay opaque — 0005). Watch touch targets: NN/g found iOS-26 glass chips
  under 44×44pt; enforce the minimum ([NN/g — Liquid Glass usability](https://www.nngroup.com/articles/liquid-glass/)).

### Prior art

- **Messages (iOS 26)** floats a glass compose field with the conversation scrolling
  under it; **first-party floating tab bars / toolbars** show the
  glass-over-scrolling pattern. Apple's **"Landmarks"** sample demonstrates
  `GlassEffectContainer`, `glassEffectID`, and `.buttonStyle(.glass)`. These validate
  the floating-bar + grouped-glass approach for an input area.

## Key Findings

1. **One container, many pieces.** The make-or-break API is `GlassEffectContainer`
   wrapping the field, mic/send, suggestions, and Open — without it the glass
   doubles up and looks wrong.
2. **Floating ≠ free.** Removing the opaque bar means the transcript scrolls under
   the controls; the **scroll-edge effect** (26) / a soft material (≤25) is what
   keeps text legible — this is required, not optional.
3. **Open must be pinned and prominent.** A `.glassProminent` Open in a fixed,
   thumb-reachable spot (recommend bottom-leading) is the consistency the user asked
   for; the suggestions must never push it around.
4. **The stack must cap.** Vertical suggestions can exceed the screen; cap to ≈3–4
   (0019 ranks them) and scroll the rest, with typing as the overflow path.
5. **Morphing sells it.** `glassEffectID` makes the changing menu of agency feel
   liquid rather than janky as chips appear/disappear each turn.
6. **It's all enhancement.** Every glass call is `iOS 26`-guarded with a material
   fallback, and must survive Reduce Transparency — the 0005 covenant.
7. **No regressions to behavior.** This is presentation only: the same `ReplyChip`s,
   the same actions, the same press-and-hold mic and send — restyled, not rewired.

## Options And Tradeoffs

### A. Glass cohesion

| Option | Looks native | Risk | Verdict |
|---|---|---|---|
| **One `GlassEffectContainer` around the whole cluster** | ✅ blends as a system | must group correctly | **recommend** |
| Per-element `.glassEffect`, no container | ❌ doubled/overlapping blurs | muddy | avoid |
| Keep `.bar`, glass pills only (today) | ok | not "floating" | the thing we're replacing |

### B. Where the Open button lives

```mermaid
flowchart TD
    Q{Open button placement — always visible, consistent}
    Q --> L[Bottom-leading, prominent glass<br/>opposite the right stack]
    Q --> B[Bottom-most of the right stack<br/>just above the input bar]
    Q --> I[Leading element inside the input row]
    L --> L1[+ never crowded by suggestions<br/>+ thumb-reachable, fixed spot<br/>- asymmetric with right stack]
    B --> B1[+ groups with the other actions<br/>- vertical position shifts as the stack grows]
    I --> I1[+ ultra-compact, always there<br/>- competes with the text field width]
    L -. recommend .-> R[Recommended]
    style R fill:#d6f5d6,stroke:#2e7d32
```

Recommend **L (bottom-leading, prominent)** — it's the most *consistent* (the stack
growing never moves it), visually distinct from the reflective suggestions, and the
most thumb-friendly. **B** is the close alternative if a single right-edge column
reads cleaner; avoid **I** (Open's importance shouldn't trade against the field).

### C. The suggestion stack height

| Option | Fits screen | Discoverability | Verdict |
|---|---|---|---|
| **Cap ≈3–4 visible, scroll the rest** | ✅ | ranked-first (0019) + type for more | **recommend** |
| Show all (up to ~9) vertically | ❌ towers off-screen | all visible | bad on small phones |
| Keep horizontal scroll | ✅ | hidden off the right edge | the thing we're replacing |

### D. Floating mechanism

| Option | Legibility | Effort | Verdict |
|---|---|---|---|
| **`.safeAreaInset` + glass bg + scroll-edge effect (26) / material (≤25)** | ✅ | med | **recommend** |
| Overlay the bar, content unaware | ❌ text collides | low | avoid |
| Keep opaque `.bar` | ✅ | — | not "floating" |

## Recommendation

**Rewrite `ChatComposer` as a single `GlassEffectContainer` holding: a right-aligned,
capped, scrollable vertical stack of bare glass suggestion buttons; a pinned,
prominent (tinted) glass **Open** button at the bottom-leading corner; and a glass
input row (field + circular glass mic/send). Float it via `.safeAreaInset(edge:
.bottom)` with the transcript scrolling underneath and a scroll-edge effect for
legibility. Animate set changes with `glassEffectID`. Guard every glass call for iOS
26 with a material fallback, and honor Reduce Transparency / Reduce Motion.**

The recommended layout (conversing state shown):

```
   ┌───────────────────────────────────────────────┐
   │  …chat messages scroll translucently under…    │   ← ScrollView under glass
   │                                                 │
   │                          ╭───────────────────╮  │
   │                          │  I'm not sure 🫧   │  │   ← suggestion pills,
   │                          ╰───────────────────╯  │     bare glass, right-aligned,
   │                          ╭───────────────────╮  │     capped & scrollable
   │                          │  Go deeper        │  │
   │                          ╰───────────────────╯  │
   │   ╭──────────────╮       ╭───────────────────╮  │
   │   │ ▸ Open Insta │       │  60-sec breather  │  │   ← Open pinned bottom-leading,
   │   ╰──────────────╯       ╰───────────────────╯  │     prominent/tinted glass
   │  ╭────────────────────────────╮  ╭───╮ ╭───╮    │
   │  │  Write your reason…        │  │🎤 │ │⬆  │    │   ← glass field + glass mic/send
   │  ╰────────────────────────────╯  ╰───╯ ╰───╯    │
   └───────────────────────────────────────────────┘
        (all of the above inside one GlassEffectContainer)
```

Concretely:

1. **`GlassEffectContainer(spacing:)`** wraps the cluster so the pieces blend; tune
   `spacing` so the input field, mic, and send merge into one bar while the
   suggestion pills stay distinct.
2. **Suggestion stack**: from `ReflectionChatView`, split `chips` into the **Open**
   chip (`.proceed`) and the rest. Render the rest as a **trailing-aligned `VStack`**
   of glass buttons, capped (e.g. `maxHeight ≈ 4 rows`, internal `ScrollView` if
   taller), most-relevant first (0019 order). Each pill: `.buttonStyle(.glass)` (26)
   / `GlassControl` (≤25), no outer chrome.
3. **Open**: a single `.buttonStyle(.glassProminent)` (tinted) button pinned
   bottom-leading, label "Open \(app)", always rendered (even with zero suggestions).
4. **Input row**: glass `TextField` capsule + circular **glass** mic (press-and-hold,
   unchanged gesture) and send (when `!draftIsEmpty`) via `.buttonStyle(.glass)`.
5. **Float**: remove `.background(.bar)`; in `ReflectionChatView` add the cluster as
   `.safeAreaInset(edge: .bottom)` (already there) with a glass background and a
   **scroll-edge effect** on the transcript so messages stay legible passing under.
6. **Morph**: give each pill a `glassEffectID(chip.id, in: namespace)` so the set
   animates when the menu of agency changes (a reply tapped, "Go deeper" dropping).
7. **Fallbacks**: extend `GlassControl` with a `glassGroup`/scroll-edge helper; on
   ≤25 use `.regularMaterial` pills and a soft bar; on Reduce Transparency render
   solid; on Reduce Motion skip the morph. Keep the message bubbles & sparkline on
   opaque/material surfaces (0005 — no data on glass).

### Glass rendering ladder (per element)

```mermaid
flowchart TD
    El["a composer control (field / mic / send / pill / Open)"] --> A{iOS 26+ ?}
    A -->|no| Mat[".regularMaterial in shape (soft bar / pills)"]
    A -->|yes| RT{Reduce Transparency ?}
    RT -->|on| Solid["opaque material (legible, no glass)"]
    RT -->|off| Glass[".glassEffect / .buttonStyle(.glass[.Prominent]) inside GlassEffectContainer"]
    Glass --> RM{Reduce Motion ?}
    RM -->|on| NoMorph["no glassEffectID morph"]
    RM -->|off| Morph["glassEffectID + namespace morph on change"]
    style Glass fill:#dbeafe,stroke:#2563eb
    style Mat fill:#d6f5d6,stroke:#2e7d32
```

### Suggestion-set morph (state)

```mermaid
stateDiagram-v2
    [*] --> AwaitingReason: ranked reason pills (top ~4) + Open + breather + leave
    AwaitingReason --> Conversing: reason picked → reflection
    Conversing --> Conversing: reply/Go-deeper → pills morph (glassEffectID)
    Conversing --> Resting: Put it down → only "Open anyway" remains
    note right of Conversing
      Open stays pinned bottom-leading the whole time;
      only the suggestion stack changes (and morphs).
    end note
```

## Example Code

> Illustrative, not compile-checked. iOS 17+ floor; iOS-26 glass paths guarded.
> Extends the repo's `GlassControl` idiom.
>
> **As-built note:** the shipped composer uses **`safeAreaBar`** (not
> `safeAreaInset`) on iOS 26 for the automatic scroll-edge blur, hand-rolled
> **`GlassControl`** (`.glassEffect` with `tint`/`interactive`) rather than
> `.buttonStyle(.glass)` (for one consistent glass mechanism + the material
> fallback), and pins **breather + Put it down** beneath the scrollable reasons so
> they're always visible. `glassEffectID` morphing was deferred in favor of a
> `.bouncy` set animation.

**Floating the bar — transcript scrolls under (in `ReflectionChatView`):**

```swift
ScrollView { LazyVStack(spacing: 8) { /* messages */ } }
    .defaultScrollAnchor(.bottom)
    .modifier(ScrollEdgeIfAvailable())          // 26: scroll-edge effect; ≤25: no-op
    .safeAreaInset(edge: .bottom) { ChatComposer(...) }   // floats; no opaque bar
```

**The composer cluster — one container, right stack, pinned Open, glass input:**

```swift
struct ChatComposer: View {
    var openChip: ReplyChip?            // the .proceed action, pinned
    var suggestions: [ReplyChip]        // everything else
    @Binding var draft: String
    // …mic/send/focus bindings as today…
    @Namespace private var glassNS

    var body: some View {
        GlassEffectContainerIfAvailable(spacing: 12) {
            VStack(alignment: .trailing, spacing: 8) {
                // Suggestions: bare glass, right-aligned, capped + scrollable.
                CappedVScroll(maxRows: 4) {
                    ForEach(suggestions) { chip in
                        GlassButton(chip) { onChip(chip.action) }
                            .glassID(chip.id, in: glassNS)     // morph on change (26)
                    }
                }
                HStack(alignment: .bottom) {
                    if let openChip {                          // pinned, prominent, bottom-leading
                        GlassButton(openChip, prominent: true) { onChip(.proceed) }
                    }
                    Spacer()
                }
                inputRow                                       // glass field + glass mic/send
            }
            .padding(.horizontal).padding(.bottom, 8)
        }
    }
}
```

**A glass button + container helpers (the 26-guarded seam, extends `GlassControl`):**

```swift
/// A plain or prominent Liquid-Glass button; material fallback ≤ iOS 25.
struct GlassButton: View {
    let chip: ReplyChip; var prominent = false; let action: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        if #available(iOS 26, *), !reduceTransparency {
            Button(action: action) { label }
                .buttonStyle(prominent ? .glassProminent : .glass)
        } else {
            Button(action: action) { label.padding(.horizontal, 14).padding(.vertical, 9) }
                .background(.regularMaterial, in: Capsule())
                .tint(prominent ? .accentColor : .primary)
        }
    }
    private var label: some View { /* symbol + chip.label + chip.detail */ }
}

/// Group glass so it blends as one system (no-op container ≤ 25).
@ViewBuilder func GlassEffectContainerIfAvailable<C: View>(spacing: CGFloat, @ViewBuilder content: () -> C) -> some View {
    if #available(iOS 26, *) { GlassEffectContainer(spacing: spacing) { content() } }
    else { content() }
}
```

## Risks And Open Questions

- **Legibility of text under the glass bar (top risk).** Messages scrolling under
  translucent glass can smear. **Mitigation:** the scroll-edge effect (26) / a soft
  material edge (≤25); keep bubbles on opaque surfaces (0005); test over light *and*
  dark, long *and* short threads; verify Dynamic Type XXL doesn't collide.
- **Tall suggestion stacks on small phones.** Up to ~9 actions in awaitingReason.
  **Mitigation:** cap ≈3–4 visible + internal scroll, 0019-ranked first, typing for
  the rest; never let the stack cover the transcript's last message or the Open
  button.
- **Doubled/overlapping blurs.** Independent `.glassEffect`s look muddy.
  **Mitigation:** one `GlassEffectContainer`; tune `spacing`; visually QA the merge
  between field/mic/send vs. the separate pills.
- **Keyboard + floating glass.** The bar must ride above the keyboard and the field
  must stay reachable. **Mitigation:** `.safeAreaInset` handles avoidance; verify the
  suggestion stack + Open don't get clipped when the keyboard is up (maybe collapse
  the stack while typing).
- **Reduce Transparency / Reduce Motion / older OS.** **Mitigation:** the guarded
  ladder above; the 0005 acceptance test — *breaks with Reduce Transparency ⇒ it was
  decoration*.
- **Open-button discoverability if it's not the brightest thing.** It must read as
  primary. **Mitigation:** `.glassProminent` + tint + fixed bottom-leading spot;
  consider a subtle icon (arrow / app glyph).
- **Performance.** Many simultaneous glass surfaces can cost GPU. **Mitigation:** one
  container, modest element count, profile on an older supported device.
- **Open — Open bottom-leading vs. bottom of the right stack?** Lean bottom-leading
  for consistency + distinctness; revisit with a quick on-device A/B.
- **Open — collapse the suggestion stack while the keyboard is up?** Likely yes (you're
  typing, not tapping) — confirm it doesn't feel like options vanished.
- **Open — should the bar tint to the app's color** (a faint per-app hue via
  `.tint`)? Possibly a nice touch; keep neutral first.

## Implementation Checklist

- [x] Add to `GlassControl.swift`: `tint` + `interactive` knobs, a **`GlassGroup`**
      (`GlassEffectContainer`) helper, and **`floatingBottomBar`** +
      **`softBottomScrollEdge`** modifiers — all `iOS 26`-guarded + Reduce-Transparency-aware.
- [x] Rewrite `ChatComposer` as a `GlassGroup`/`GlassEffectContainer` cluster:
      right-aligned, **capped + scrollable** vertical suggestion stack (bare glass,
      no chrome); glass input row (field + circular glass mic/send).
- [x] Pin **Open** as a single tinted/prominent glass button, bottom-leading, always
      present; split out of `chips` (the `.proceed` action).
- [x] Pin the secondary actions (**breather, Put it down**) always-visible beneath
      the scrollable suggestions (so they're never scrolled away).
- [x] Remove `.background(.bar)`; float the cluster via **`safeAreaBar`** (26) /
      `safeAreaInset` (≤25); add the **scroll-edge effect** to the transcript so
      messages scroll legibly underneath.
- [~] _Morphing:_ `.bouncy` set animation on suggestion changes shipped;
      `glassEffectID(chip.id, in: ns)` shape-morph **deferred**.
- [x] Keep behavior identical: same `ReplyChip`s/actions, press-and-hold mic, send
      on draft, recording indicator (restyled to glass).
- [x] Collapse the suggestion stack while the keyboard is up (Open + pinned actions
      + field stay reachable).
- [x] Fallbacks: `.regularMaterial` pills + `.bar` ≤ iOS 25; Reduce-Transparency
      solid via `GlassControl`; system handles Reduce Motion.

## Validation Checklist

- [x] On **iOS 26**, the bar is Liquid Glass and **floats** (`safeAreaBar`); chat
      messages scroll **translucently underneath** it. _Verified in-sim._
- [x] Suggestion buttons are **bare glass, stacked vertically on the right**, no
      surrounding chrome; the set animates (`.bouncy`) when it changes. _Verified;
      `glassEffectID` shape-morph deferred._
- [x] **Open <app>** is glass, **tinted/prominent**, in a **fixed** bottom-leading
      spot, visible in every state regardless of suggestion count. _Verified
      (awaitingReason + conversing)._
- [x] The **mic and send** buttons are glass; press-and-hold record and send-on-draft
      still work. _Verified (mic glass; behavior unchanged)._
- [x] With **many** suggestions (awaitingReason), the reason stack caps + scrolls and
      never covers the transcript; **breather + Put it down stay pinned/visible** and
      Open never moves. _Verified._
- [~] On **iOS < 26**, the composer falls back to materials + `.bar`. _Code-guarded;
      not runtime-verified (no <26 simulator on hand)._
- [~] **Reduce Transparency** → solid surfaces (via `GlassControl`/`.identity`-style
      fallback); **Reduce Motion** → system cross-fade. _Guarded; spot-check on
      device recommended._
- [ ] **Dynamic Type** (XXL) doesn't clip labels or break the layout; VoiceOver reads
      Open + each suggestion correctly. _To validate on device._
- [x] No behavior regressions vs. 0018–0020 (same actions, deep-link, menu of agency).
      _Verified: reason→reflection→actions all intact._
- [x] No **data on glass**: message bubbles + the stats sparkline stay on
      opaque/material surfaces; only controls are glass (0005). _Verified._

## References

- Liquid Glass core: [Apple — Adopting Liquid Glass](https://developer.apple.com/documentation/TechnologyOverviews/adopting-liquid-glass) ·
  [`glassEffect(_:in:)`](https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)) ·
  [`GlassEffectContainer`](https://developer.apple.com/documentation/swiftui/glasseffectcontainer) ·
  [`GlassButtonStyle`](https://developer.apple.com/documentation/swiftui/glassbuttonstyle) ·
  [`GlassProminentButtonStyle`](https://developer.apple.com/documentation/swiftui/glassprominentbuttonstyle)
- Floating bar + scroll edge: [`safeAreaBar`](https://developer.apple.com/documentation/swiftui/view/safeareabar(edge:alignment:spacing:content:)) ·
  [`scrollEdgeEffectStyle(_:for:)`](https://developer.apple.com/documentation/swiftui/view/scrolledgeeffectstyle(_:for:)) ·
  [morphing with `glassEffectID`](https://www.createwithswift.com/morphing-glass-effect-elements-into-one-another-with-glasseffectid/)
- WWDC25: [219 — Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/) ·
  [323 — Build a SwiftUI app with the new design](https://developer.apple.com/videos/play/wwdc2025/323/) ·
  [356 — Get to know the new design system](https://developer.apple.com/videos/play/wwdc2025/356/)
- Guidance / prior art: [NN/g — Liquid Glass usability review](https://www.nngroup.com/articles/liquid-glass/) ·
  [LiquidGlassReference (community)](https://github.com/conorluddy/LiquidGlassReference) ·
  Messages (iOS 26) compose bar — the reference floating-composer pattern
- Internal: [0005 — Visual Design / Liquid Glass](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) ·
  [0018 — Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md) ·
  [0019 — Per-App Reason Ranking](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md) ·
  [0020 — AI-Guided Introspection](0020_%5B_%5D_AI_GUIDED_INTROSPECTION_AND_SCRIPTED_FLOWS.md)
</content>

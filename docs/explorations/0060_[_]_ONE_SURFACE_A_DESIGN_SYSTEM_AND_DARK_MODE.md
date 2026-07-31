# One Surface: A Design System And Dark Mode

> Scope note: **iOS/macOS app only.** The marketing site (`site/`) and the
> review bench (`lab/`, 0057/0058) are explicitly out of scope. The Safari
> extension's own UI is out of scope too; only the in-app web reflection
> (`WebReflectionView`) is in.

## Problem Statement

The app currently speaks **three unrelated visual languages**, and which one
you get depends entirely on which screen you happen to be on:

1. **The intercept** (`QuickReflectionView`) — a bespoke, hand-drawn "paper"
   look: warm off-white ground, near-black ink, a sand-coloured disc for the
   mic, no accent colour at all, fixed point sizes, custom capsule buttons.
   It is the most-seen screen in the product and the only one that was
   actually *designed*.
2. **The app body** (home, mirror, settings, journal, tracked apps, help) —
   stock SwiftUI. `List`, `Form`, grouped backgrounds, system blue accent,
   `.rounded` system font, semantic `.primary`/`.secondary`. It looks like a
   settings screen because it is literally built out of settings-screen parts.
3. **The wrapped review** — five dark gradient cards with white text, pinned
   to `colorScheme == .dark` regardless of the system.

Language 3 is *deliberate* and should stay (0045 calls it "the review's
once-a-week costume moment"). Languages 1 and 2 are not a deliberate
contrast — they are two different eras of the codebase sitting next to each
other. Walking from the intercept into the mirror feels like walking out of
the product and into its preferences.

Two consequences follow, and they are the reason this is worth doing now:

- **Dark mode is impossible today.** Not "unstyled" — impossible. The
  intercept hardcodes a light palette (`0xFBFAF7` ground, `0x1D1D1F` ink) with
  no dark counterpart, so a user in dark mode gets a system-dark home screen
  and then a flashbang white intercept every time they reach for an app. The
  intercept fires at night more than at any other time (that is the whole
  premise of the trigger-window chart).
- **Every visual decision is a one-off.** There is no `Card`, no
  `PrimaryButton`, no `ActionStack`, no type scale. The button reordering
  landed this week (secondary above primary, so the ink capsule never moves
  between screens) had to be done by hand with a comment explaining the magic
  numbers, because nothing owns that layout.

The attached home-screen mockup is the resolution: it takes the intercept's
paper language (warm ground, ink headline, sand avatar chips, floating white
card group) and applies it to the home screen — greeting, a sentence-shaped
stat headline, a dot-plot of today's reaches, and a "Your mirrors" card with
per-app counts and a "Pause all" action.

## Executive Summary

**The good news: the custom design language is seven hex literals in one
file.** There is no sprawling bespoke styling to untangle —
`QuickReflectionView.swift:44-50` *is* the design system, it just has
`private static` in front of it and lives inside a view. Everything else in
the app is semantic (`.primary`, `.secondary`, `Color.accentColor`) and
therefore already dark-mode-correct by accident.

That makes the work far smaller than "unify the app's design" usually is:

| Phase | What | Size |
|---|---|---|
| 0 | Extract the seven colours + spacing + type scale into `DesignSystem/` tokens (light values only, but the token set is dark-*complete* — see below), plus an `AccentColor` asset (there is none — the app's accent is accidental system blue) | Small |
| 1 | Build the six components the mockup implies (`Card`, `AppRow`, `ActionStack`, `StatHeadline`, `DotPlot`, `SectionLabel`) | Medium |
| 2 | Rebuild home per the mockup on those components | Medium |
| 3 | Bring the mirror screen onto the same components | Medium |
| 4 | Utility screens inherit ground + tint only | Small |
| 5 | Dark mode: design the night palette, then swap token backings inside `Tokens.swift` — no view changes | Small code, real design |

Dark mode is deliberately **last-but-independent**: phase 0 plumbs every view
through semantic tokens, so phase 5 can land any time after it, in parallel
with 1–4. The values wait until someone has chosen them on a real screen at
night; the plumbing doesn't wait for the values.

Recommended: **code-defined semantic tokens** (a `Tokens.swift` in
`DesignSystem/`, built on a `Color(light:dark:)` helper over
`UIColor(dynamicProvider:)`/`NSColor(name:dynamicProvider:)`), not asset-catalog
colour sets. Rationale: the repo already has `Color+Hex.swift` and a
`PlatformCompat.swift` precedent, the whole codebase is reviewed as source
(these docs cite line numbers constantly), and colour sets would move the
truth into an Xcode editor that never appears in a diff. This repo's culture
is "read the file."

Three things that must **not** change:

- The wrapped cards stay a forced-dark costume
  (`WrappedCardFace.swift:67`, `ShareCardView.swift:31`). Their share PNG must
  render identically whatever the system appearance is.
- The Mac target shares these views, so tokens must compile on macOS 14.
- Liquid Glass stays *controls-only* (0005's one rule). The intercept already
  learned this the hard way — see the comment at
  `QuickReflectionView.swift:117-119` about glass casting a dark halo on the
  flat paper ground.

The biggest genuine risk is not colour, it is **type**: the intercept uses 69
fixed `.system(size:)` calls across the app and ignores Dynamic Type entirely.
Moving to a relative scale is the right call and will visibly reflow the most
important screen in the product.

## Current State In The Repository

### The three languages, mapped

```mermaid
flowchart TB
    subgraph L1["Language 1 — the intercept (designed)"]
        QRV["QuickReflectionView.swift<br/>7 hex literals, fixed pt sizes<br/>no accent, custom capsules"]
        WRV["WebReflectionView.swift<br/>partly stock, partly this"]
    end
    subgraph L2["Language 2 — the app body (stock)"]
        HOME["TargetsListView — List + navigationTitle"]
        MIR["MirrorView — List + Charts + section hacks"]
        SET["SettingsView / TrackedApps / Journal / Help — Form"]
        ONB["OnboardingFlow — VStack + Divider"]
    end
    subgraph L3["Language 3 — the wrapped costume (deliberate)"]
        WCF["WrappedCardFace — 5 gradients, forced dark"]
        SCV["ShareCardView — renders the PNG"]
    end
    QRV -- "user taps through" --> HOME
    HOME --> MIR
    HOME -- "once a week" --> WCF
    style L1 fill:#ECE5D8,stroke:#1D1D1F,color:#1D1D1F
    style L2 fill:#E8EDF5,stroke:#39518F,color:#1D1D1F
    style L3 fill:#2A1B3D,stroke:#7A4FB5,color:#FFFFFF
```

### The entire custom palette (`QuickReflectionView.swift:44-50`)

```swift
private static let ink            = Color(hex: 0x1D1D1F)
private static let sand           = Color(hex: 0xECE5D8)                 // mic disc, check disc
private static let screenBG       = Color(hex: 0xFBFAF7)                 // warm off-white
private static let secondaryLabel = Color(hex: 0x3C3C43, opacity: 0.55)  // wordmark
private static let tertiaryLabel  = Color(hex: 0x3C3C43, opacity: 0.45)  // placeholder
private static let cursor         = Color(hex: 0x1D1D1F, opacity: 0.60)
private static let gutter: CGFloat = 16
```

A grep for `Color(hex:` across `AttentionMirror/` returns **7 hits, all in
this one file** (plus the initializer itself in
`DesignSystem/Color+Hex.swift`). The eighth hex in the codebase, `0xFFCD6E`,
lives in `Color+Hex.swift`'s doc comment as an example.

### What `DesignSystem/` contains today (217 lines total)

| File | Lines | What it actually is |
|---|---|---|
| `Color+Hex.swift` | 12 | A hex initializer. No colours. |
| `GlassControl.swift` | 48 | iOS 26 Liquid Glass wrapper with a material fallback and a `reduceTransparency` escape. Genuinely good; keep as-is. |
| `NumberEmphasis.swift` | 21 | `emphasizingNumbers(_:)` — bolds digits inside prose via presentation intent. Used by the wrapped cards. |
| `PlatformCompat.swift` | 136 | iOS↔macOS modifier shims. The precedent for "shared views, one shim file." |

So the folder is named `DesignSystem` but contains **zero tokens** — no
colours, no type scale, no spacing, no radii, no components.

### Typography is split down the middle

- **69** fixed-size calls: `.font(.system(size: N, weight: .w))`. Sizes in
  use: 12, 13, 15 (×3), 16, 17 (×2), 18, 20, 21, 25 (×2), 32, 34, 40, 56, 72,
  88. No scale, no rhythm — 15 distinct sizes for one app.
- **~33** semantic calls: `.caption` (14), `.footnote` (9), `.subheadline`
  (4), `.callout` (4), `.largeTitle`, `.headline`.
- **12 files** reach for `design: .rounded` — the app body's de-facto brand
  font — while the intercept uses the default (SF Pro) at fixed sizes. **The
  two languages do not even share a typeface variant.**

Fixed sizes mean the intercept ignores Dynamic Type completely. The wrapped
cards do this *on purpose* (`.dynamicTypeSize(.large)` at
`WrappedCardFace.swift:69`, with a documented plain-scroll fallback at
accessibility sizes); the intercept does it by accident.

### Colour: semantic everywhere except the one designed screen

- 47 × `.foregroundStyle(.secondary)`, 10 × `.primary`, 2 × `.tertiary` — all
  automatically dark-mode-correct.
- 10 × `Color.accentColor` (`PausedBanner.swift:15,29`,
  `TrackedAppsView.swift:30,95,96`, `TrackedSitesView.swift:34,63`,
  `SafariSetupView.swift:91,92`, `MirrorView.swift:277`).
- **`Assets.xcassets` contains only `AppIcon.appiconset`.** There is no
  `AccentColor` colour set, so `Color.accentColor` resolves to **system
  blue** — a colour that appears nowhere in any design, and which directly
  contradicts the intercept's own spec comment: *"No accent colour — ink +
  sand carry everything."* Half the app has an accent the other half declares
  doesn't exist.

### Dark mode: current state is "unhandled"

```mermaid
stateDiagram-v2
    [*] --> SystemLight
    [*] --> SystemDark
    SystemLight --> AppBody: correct (semantic colors)
    SystemLight --> Intercept: correct (by luck, palette is light)
    SystemLight --> Wrapped: correct (forced dark costume)
    SystemDark --> AppBodyD: correct (semantic colors)
    SystemDark --> InterceptD: BROKEN. white flashbang
    SystemDark --> WrappedD: correct (already dark)
    AppBodyD: App body, dark
    InterceptD: Intercept, still 0xFBFAF7
    WrappedD: Wrapped, unchanged
```

No `preferredColorScheme` anywhere, no `UIUserInterfaceStyle` in `project.yml`
— the app follows the system, and the intercept simply doesn't participate.
The only `colorScheme` references in the codebase are the two deliberate
`.environment(\.colorScheme, .dark)` pins on the wrapped surfaces.

### The home screen today vs. the mockup

`TargetsListView.swift:161-192` is a plain `List` with three sections: the
paused banner (chromeless), the weekly-review row, and the targets. Rows are
`HStack { SF Symbol; name; Spacer }` (`TargetRow`, lines 259-273). The screen
title is a stock `.navigationTitle("Attention Mirror")`.

The mockup asks for, in order: a date line, a "Good evening." greeting, a
sentence-shaped headline stat (*"You reached for your apps 23 times today"*),
a **dot-plot** of today's reaches by hour with 9 AM / 2 PM / 7 PM axis labels,
a "Your mirrors" / "Pause all" header row, and a floating white card holding
three app rows with **letter avatars on sand chips** and a per-app "14 today"
count with a chevron.

Gap analysis:

| Mockup element | Exists? | Notes |
|---|---|---|
| Warm ground `#FBFAF7` | Intercept only | Token, phase 0 |
| Greeting + date | No | New; needs a time-of-day rule |
| Headline stat sentence | Close | `MirrorView.todayHeadline:321-326` does exactly this per-app; needs an all-apps version |
| Dot-plot by hour | No | `MirrorStats.byHour` already returns the 24-bucket histogram; only the mark is new |
| Sand letter avatars | No | Today rows use `target.sfSymbol` |
| Per-app "14 today" | No | Trivially derivable from the same query |
| Floating white card | No | `List` supplies grouped rows instead |
| "Pause all" inline | Toolbar | Currently a toolbar button (`TargetsListView.swift:61`) |
| Weekly review row | Yes, not in mockup | Must not get lost in the redesign |
| Paused banner | Yes, not in mockup | Ditto — a forgotten pause silently disables the product |

### Other findings that constrain the work

- **No UI snapshot tests exist.** `AttentionMirrorTests/` has 21 files; the
  only rendering-adjacent one is `DocumentGoldenTests` (0057), which golden-
  tests the *review JSON document*, not pixels. `scripts/record-goldens.sh`
  is about the app↔bench contract. A visual refactor has **zero automated
  guard**.
- **The Mac target shares every view** (`AttentionMirrorMac/` has its own
  `ReflectionPanel` but reuses the rest). Deployment targets are
  iOS 17.0 / macOS 14.0 (`project.yml:4-8`), so tokens must not require iOS 18+
  API without a fallback.
- **Section headers already fight the stock look.** `MirrorView.swift:306-317`
  carries a five-line comment explaining why it re-colours `List` headers to
  escape "three washed-out labels." That is the app body pushing against
  `List` and losing — evidence for moving off it on the content screens.
- **Charts are already themed by hand**: `MirrorView.swift:202` uses
  `Color.primary` vs `Color.secondary.opacity(0.45)` for the two compared
  weeks; `Sparkline.swift` defaults to `.primary`. These need to become
  chart tokens, not `.primary`, once the ground is warm paper rather than
  system white.

## External Research

**Semantic tokens over literal names is the settled consensus.** SwiftUI's own
system is the model — "primary text on system background," not "black text on
white" — and the guidance is uniform that a design system should expose
`surface`/`onSurface`/`primary` style names so an entire scheme can be swapped
without touching a single view ([Design Systems
Collective](https://www.designsystemscollective.com/building-a-swiftui-design-system-part-1-color-2ea75035e691),
[theswiftk.it](https://theswiftk.it.com/blog/swiftui-dark-mode-design-tokens-guide)).

**Asset catalog vs code-defined is a genuine 50/50 in the field.** The
tradeoff, per [Bugfender](https://bugfender.com/blog/swiftui-color/) and the
[Apple developer forum thread on appearance support without an asset
catalog](https://developer.apple.com/forums/thread/739085): asset catalogs are
more visual and give free light/dark variants; code-defined offers type safety,
flexibility, and reviewability. Several sources describe a `Color(light:dark:)`
convenience; the portable, verifiable construction underneath it is
`UIColor(dynamicProvider:)` on iOS and `NSColor(name:dynamicProvider:)` on
macOS — that's what I'd build against rather than relying on an SDK
initializer whose availability should be checked in Xcode first.

**Dynamic Type with a custom scale has one correct answer: `relativeTo:`.**
`Font.custom(name, size: 24, relativeTo: .headline)` starts at 24pt and scales
with the user's Headline setting; using `fixedSize:` instead pins it and is
explicitly called out as an accessibility problem
([Sarunw](https://sarunw.com/posts/swiftui-scale-custom-font-dynamic-type/),
[Use Your Loaf](https://useyourloaf.com/blog/scaling-custom-swiftui-fonts-with-dynamic-type/),
[Hacking with Swift](https://www.hackingwithswift.com/quick-start/swiftui/how-to-use-dynamic-type-with-a-custom-font)).
The design-system pattern is a style dictionary that maps a token to
`(size, textStyle, weight)` and returns the scaled font. Since this app uses
the *system* font, the equivalent is
`.system(size:weight:design:)` wrapped in `ScaledMetric`, or more simply
`.system(.title2, design: .rounded).weight(.bold)` — the app body already does
this in 12 files, so the scale should be expressed in **text styles**, not
points.

**Theming via `@Environment` is available but is a step past what's needed.**
The [`@Entry` macro](https://www.avanderlee.com/swiftui/entry-macro-custom-environment-values/)
(Xcode 16+) removes the old `EnvironmentKey` boilerplate, and an
environment-injected `AppTheme` re-renders reactively on change. That machinery
earns its keep when you ship multiple themes; with one brand it adds an
indirection to every call site for no current benefit.

**Liquid Glass guidance reinforces the existing rule.** The consistent advice
for iOS 26 is to apply glass *sparingly*, on controls and navigation, over a
content layer — "design first in Default Light, then adjust for Dark"
([Donny Wals](https://www.donnywals.com/designing-custom-ui-with-liquid-glass-on-ios-26/),
[mockflow](https://mockflow.com/blog/designing-ios-26-screens-with-liquid-glass-design)).
That is exactly 0005's "data never renders directly on glass" rule, which
`GlassControl` already enforces. Nothing here should change it.

## Key Findings

1. **The design system is a 60-line file away, not a rewrite.** Seven hex
   literals in one file constitute the entire custom language.
2. **Dark mode is one token pair per colour plus an accent decision.** The app
   body is already correct; only the intercept and the missing `AccentColor`
   asset block it.
3. **The app has an accent colour it never chose.** No `AccentColor` colour
   set → system blue, in ten places, contradicting the intercept's stated
   "no accent" rule. This must be decided before dark mode, because it changes
   every stock control's tint.
4. **Type is the real work.** 69 fixed sizes, 15 distinct values, two typeface
   variants across two languages, and the most-seen screen ignores Dynamic
   Type. The scale should be expressed as text styles + `design: .rounded`, so
   it scales for free.
5. **The mockup implies leaving `List` on the home screen.** A floating card
   with hairline dividers and a custom header row is not a `List` — it's a
   `ScrollView` + a `Card` component. That trades away swipe actions, edit
   mode, and free `List` behaviours. On home that's fine (there are no swipe
   actions today); it would be a bad trade on Settings/TrackedApps.
6. **Three screen classes want three treatments**, and pretending otherwise is
   what produced the current mess:
   - *Canvas* screens (intercept, home, mirror) — paper ground, tokens,
     custom components.
   - *Utility* screens (Settings, TrackedApps, TrackedSites, Help,
     Diagnostics, PilotDesk, ModelLab) — keep `Form`/`List`, inherit tokens
     via tint + background only. These *should* look like system screens.
   - *Costume* (wrapped) — untouched.
7. **No visual regression guard exists**, and the one screen where a
   regression is most expensive (the intercept) is also the one being changed
   most.
8. **Two components would have prevented this week's one-off.** The
   secondary-above-primary button stack and the "same pixels across screens"
   comment in `QuickReflectionView.swift:169-172` is exactly what an
   `ActionStack` component owns.

## Options And Tradeoffs

### A. Where the tokens live

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **A1. Asset catalog colour sets** | Free light/dark; visual editing; designer-editable without Swift | Truth lives in an Xcode UI, invisible in diffs and in these docs; `project.yml`-generated project makes review noisier; no compile-time names without a generator | No |
| **A2. Code-defined `Tokens.swift`** ✅ | One reviewable file; compile-time names; matches `Color+Hex`/`PlatformCompat` precedent; testable; works on both platforms | Dark values are hex in code, not visually previewed | **Yes** |
| **A3. Environment-injected `AppTheme`** | Runtime theme swapping; reactive | Indirection at every call site for a benefit (multiple themes) that doesn't exist | Not yet — A2's shape can grow into this later |

### B. How far to re-skin

| Option | What | Cost | Risk |
|---|---|---|---|
| **B1. Tokens only** | Extract + dark values. Zero visual change in light mode. | Small | Very low. Dark mode ships, cohesion doesn't improve. |
| **B2. Tokens + components + canvas screens** ✅ | B1, plus six components, plus home and mirror rebuilt on them. Utility screens keep `Form` but inherit ground + tint. | Medium | Moderate — home and mirror are rewritten with no snapshot guard. |
| **B3. Everything** | B2 plus Settings/TrackedApps/Help off `Form` | Large | High. Loses free platform behaviours, hurts the Mac target, and makes genuinely-utility screens worse. |

**B2.** The mockup is a canvas-screen mockup; nobody is asking for a bespoke
Settings screen, and system-looking settings are a feature.

### C. The accent question (must be decided before dark mode)

| Option | Consequence |
|---|---|
| **C1. Ink as accent** (`#1D1D1F` / near-white in dark) | Fully consistent with the intercept's "no accent" rule. But `.borderedProminent` buttons, toggles, and the unviewed-review dot all become monochrome — toggles especially read as "off" when they're on. |
| **C2. Sand as accent** (`#ECE5D8`) | Too low-contrast for a tint colour; fails on white cards. |
| **C3. Keep a real accent, but choose it** — a warm ink-compatible hue registered as an `AccentColor` asset with a dark variant ✅ | Keeps affordances legible (toggles, links, the "new" dot), stops the accidental blue, and lets the intercept keep being accent-free by simply not using it. |

**C3.** The intercept's rule is "this screen carries no accent," not "the app
owns no accent." Toggle affordance is worth more than absolute purity, and the
accent stays out of the canvas screens.

### D. Home screen: `List` or `ScrollView`

| Option | Pros | Cons |
|---|---|---|
| **D1. Keep `List`, restyle rows** | Free scrolling, separators, accessibility, future swipe actions | Cannot produce the mockup's floating-card-on-warm-ground look without fighting `List` — the same fight `MirrorView.swift:306` is already losing |
| **D2. `ScrollView` + `Card`** ✅ | Matches the mockup exactly; the card becomes a reusable component the mirror also needs | Re-implement separators and row press states; no free swipe-to-delete (not used today) |

**D2** for home, with the paused banner and weekly-review row carried across
as first-class cards — losing either would be a functional regression, not a
cosmetic one.

## Recommendation

Ship in five phases, each independently mergeable and device-testable. Phases
0–1 are worth doing even if 2–4 never happen, because they unblock dark mode.

```mermaid
flowchart LR
    P0["Phase 0<br/>Tokens + AccentColor<br/><i>light values, dark-ready</i>"] --> P1["Phase 1<br/>Components<br/>Card / ActionStack / …"]
    P1 --> P2["Phase 2<br/>Home per mockup"]
    P1 --> P3["Phase 3<br/>Mirror on components"]
    P2 --> P4["Phase 4<br/>Utility screens inherit<br/>ground + tint only"]
    P3 --> P4
    P0 -.->|any time after 0| P5["Phase 5<br/>Dark mode<br/><i>night values, Tokens.swift only</i>"]
```

### The token architecture

```mermaid
flowchart TB
    subgraph prim["Primitives — private, never referenced by a view"]
        HEX["ink900 / ink600 / sand200 / paper50 / paper900 …"]
    end
    subgraph sem["Semantic tokens — what views name"]
        BG["surface / surfaceRaised / surfaceSunken"]
        FG["textPrimary / textSecondary / textTertiary / onInk"]
        AC["accent / chartPrimary / chartMuted / divider"]
    end
    subgraph comp["Components"]
        C1["Card"]
        C2["ActionStack"]
        C3["AppRow"]
        C4["StatHeadline"]
        C5["DotPlot"]
        C6["SectionLabel"]
    end
    subgraph scr["Screens"]
        S1["QuickReflectionView"]
        S2["TargetsListView"]
        S3["MirrorView"]
    end
    prim --> sem --> comp --> scr
    sem -.-> scr
```

Rules, in order of importance:

1. **A view never names a primitive.** `Tokens.ink900` is `private`;
   `Tokens.textPrimary` is what a view sees. This is the whole reason dark
   mode becomes a one-line change per token.
2. **The token set is dark-complete even while the values are light-only.**
   Phase 0 ships plain light values, but every token dark mode will *need*
   must exist from day one — `onInk` (not `.white`), `chartPrimary` (not
   `.primary`) — so that phase 5 is a diff inside `Tokens.swift` and never a
   view hunt. When the night palette is chosen, each backing swaps to a
   `Color(light:dark:)` pair whose initializer requires both values; from
   that point a token without a dark value cannot compile.
3. **Type is expressed in text styles, not points.** `.display`, `.headline`,
   `.body`, `.caption` map to `(TextStyle, weight, design)`. Fixed sizes
   survive only where a design genuinely pins them (the hero mic glyph, the
   wrapped cards).
4. **Wrapped is exempt.** `WrappedPalette` stays where it is and keeps its
   forced-dark environment. Add a comment saying so, or someone will
   "unify" it.
5. **Utility screens get ground + tint, nothing else.** No `Form` row is
   re-skinned by hand.

### What the intercept becomes

`QuickReflectionView` loses its seven `private static let`s and gains dark
mode for free. Its bespoke button stack (lines 169-193, the code touched this
week) becomes:

```swift
ActionStack {
    ActionStack.Secondary("See your \(target.displayName) mirror") { seeMirror() }
    ActionStack.Primary("Open \(target.displayName)") { openTarget() }
}
```

and the "primary lands on the same pixels across screens" invariant stops
being a comment about magic numbers and becomes a property of the component —
which is the actual point of a design system.

## Example Code

### `DesignSystem/DynamicColor.swift` — phase 5, shown here for shape

This file does not exist until the dark phase; during phases 0–4 every token
is backed by a plain `Color(hex:)`. It is included so the destination is
concrete: when the night values are chosen, each token's backing swaps to
this initializer and nothing outside `Tokens.swift` changes.

```swift
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension Color {
    /// A colour that resolves per appearance. Both values are required —
    /// a token without a dark value is the bug this whole file exists to
    /// prevent (0060).
    init(light: UInt, dark: UInt, lightOpacity: Double = 1, darkOpacity: Double = 1) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(Color(hex: dark, opacity: darkOpacity))
                : UIColor(Color(hex: light, opacity: lightOpacity))
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(Color(hex: dark, opacity: darkOpacity))
                : NSColor(Color(hex: light, opacity: lightOpacity))
        })
        #endif
    }
}
```

### `DesignSystem/Tokens.swift`

```swift
import SwiftUI

/// The app's design tokens (0060). Views name *semantic* tokens only;
/// the primitives below are private so a colour can never be spent
/// without a meaning attached to it.
///
/// The wrapped review is deliberately exempt: its five gradients are a
/// once-a-week costume (0045) and are pinned to dark on purpose. Do not
/// fold WrappedPalette into this file.
enum Tokens {

    // MARK: Primitives (private — never referenced by a view)

    private static let paper50  = 0xFBFAF7   // warm off-white ground
    private static let paper100 = 0xFFFFFF   // raised card, light
    private static let sand200  = 0xECE5D8   // mic disc, avatar chip
    private static let ink900   = 0x1D1D1F   // near-black
    private static let ink600   = 0x3C3C43   // system label grey, pre-opacity
    private static let night900 = 0x131211   // warm near-black ground
    private static let night800 = 0x1E1C1A   // raised card, dark
    private static let sandDark = 0x33302B   // sand's dark counterpart
    private static let bone100  = 0xF2EFE9   // near-white ink, dark mode

    // MARK: Surfaces

    static let surface       = Color(light: paper50,  dark: night900)
    static let surfaceRaised = Color(light: paper100, dark: night800)
    static let chip          = Color(light: sand200,  dark: sandDark)

    // MARK: Text

    static let textPrimary   = Color(light: ink900, dark: bone100)
    static let textSecondary = Color(light: ink600, dark: bone100,
                                     lightOpacity: 0.55, darkOpacity: 0.60)
    static let textTertiary  = Color(light: ink600, dark: bone100,
                                     lightOpacity: 0.45, darkOpacity: 0.45)
    /// Text ON the ink capsule — not `.white`, which is wrong in dark mode.
    static let onInk         = Color(light: paper100, dark: night900)
    static let cursor        = Color(light: ink900, dark: bone100,
                                     lightOpacity: 0.60, darkOpacity: 0.70)
    static let divider       = Color(light: ink600, dark: bone100,
                                     lightOpacity: 0.12, darkOpacity: 0.14)

    // MARK: Charts (were `.primary` / `.secondary` — wrong on warm paper)

    static let chartPrimary = textPrimary
    static let chartMuted   = Color(light: ink600, dark: bone100,
                                    lightOpacity: 0.30, darkOpacity: 0.30)

    // MARK: Layout

    static let gutter: CGFloat      = 16
    static let cardRadius: CGFloat  = 20
    static let rowHeight: CGFloat   = 60
    enum Space { static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 16,
                      l: CGFloat = 24, xl: CGFloat = 34 }
}

/// The type scale, in text styles so Dynamic Type works for free (0060).
/// Fixed point sizes survive only where a design pins them on purpose.
extension Font {
    static let amDisplay  = Font.system(.largeTitle, design: .rounded).weight(.bold)
    static let amHeadline = Font.system(.title2,     design: .rounded).weight(.semibold)
    static let amBody     = Font.system(.body,       design: .rounded)
    static let amAction   = Font.system(.callout,    design: .rounded).weight(.semibold)
    static let amLabel    = Font.system(.subheadline, design: .rounded).weight(.semibold)
    static let amCaption  = Font.system(.caption,    design: .rounded)
}
```

### `DesignSystem/ActionStack.swift` — the component that owns this week's fix

```swift
import SwiftUI

/// The bottom action block. Secondary sits ABOVE primary so the primary
/// capsule lands on identical pixels on every screen that uses this
/// (0060; the invariant used to be a comment in QuickReflectionView).
struct ActionStack<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: Tokens.Space.m) { content() }
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, 10)
    }

    struct Primary: View {
        let title: String
        let action: () -> Void
        init(_ title: String, action: @escaping () -> Void) {
            self.title = title; self.action = action
        }
        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(.amAction)
                    .foregroundStyle(Tokens.onInk)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Capsule().fill(Tokens.textPrimary))
            }
            .buttonStyle(.plain)
        }
    }

    struct Secondary: View {
        let title: String
        let action: () -> Void
        init(_ title: String, action: @escaping () -> Void) {
            self.title = title; self.action = action
        }
        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
    }
}
```

### `DesignSystem/DotPlot.swift` — the mockup's chart

```swift
import SwiftUI

/// Today's reaches as a dot column per hour (0060 mockup). Reads as
/// "how many times, when" without a y-axis — one dot is one reach, so
/// the count is literally countable. Feed it MirrorStats.byHour output.
struct DotPlot: View {
    let hourly: [Int]          // 24 buckets
    var range: ClosedRange<Int> = 9...19   // shown window
    var dot: CGFloat = 7

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(range), id: \.self) { hour in
                    VStack(spacing: 5) {
                        Spacer(minLength: 0)
                        ForEach(0..<hourly[hour], id: \.self) { _ in
                            Circle().fill(Tokens.chartPrimary)
                                .frame(width: dot, height: dot)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Rectangle().fill(Tokens.divider).frame(height: 1)
            HStack {
                Text(label(range.lowerBound))
                Spacer()
                Text(label((range.lowerBound + range.upperBound) / 2))
                Spacer()
                Text(label(range.upperBound))
            }
            .font(.amCaption)
            .foregroundStyle(Tokens.textTertiary)
        }
        .accessibilityElement()
        .accessibilityLabel(summary)
    }
}
```

### What a migrated screen looks like

```swift
// Before (QuickReflectionView.swift:170-187, today)
Button { openTarget() } label: {
    Text("Open \(target.displayName)")
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(Capsule().fill(Self.ink))
}
.buttonStyle(.plain)

// After
ActionStack {
    ActionStack.Secondary("See your \(target.displayName) mirror") { seeMirror() }
    ActionStack.Primary("Open \(target.displayName)") { openTarget() }
}
```

## Risks And Open Questions

**Risks**

1. **No visual regression guard.** The intercept is the product's most
   critical screen and has zero test coverage of its layout. Mitigation:
   add `ImageRenderer`-based snapshot tests for the intercept's four states
   (main, typing, recording, saved) × light/dark **before** phase 2. The
   pattern already exists in `ShareCardView.swift` — it renders the wrapped
   card to a PNG.
2. **Dynamic Type migration reflows the intercept.** Moving from
   `.system(size: 25)` to `.system(.title2)` changes the headline's size at
   default settings. Expect to re-tune, and check XXL and the accessibility
   sizes on device — the prompt block already uses `fixedSize(vertical:)` and
   will grow rather than truncate.
3. ~~**A warm dark palette is a real design decision, not an inversion.**~~
   **Resolved (2026-07-31).** Design supplied the night palette, and it is
   the one now in `Tokens.swift`: ground `#171614`, card `#211F1C`, ink
   `#F4F1EA`, and sand shifted to umber `#3B362C` rather than merely
   darkened. Secondary/tertiary/hairline all derive from `#EBE6DA` at
   0.55 / 0.40 / 0.10. The stated principles — keep the warm cast, never a
   pure black or grey; treat sand as shadow rather than dimmed paper; drop
   shadows entirely so a card separates by tone — are recorded in the
   `Tokens` doc comment, because they are what a future token must satisfy.
   Still worth an on-device look at night, but it is no longer a guess.
4. **Glass over the paper ground already misbehaved once.**
   `QuickReflectionView.swift:117-119` documents the halo that
   `.interactive()` glass cast on the flat background. Phase 3's floating
   card on the same ground may hit the same class of problem. Keep
   `GlassControl(interactive: false)` as the default on canvas screens.
5. **`Color.accentColor` changing tints ten places at once**, including
   toggles in Settings and the unviewed-review dot. Land C3 as its own
   commit so it can be reverted independently.
6. **Mac regressions are invisible from iOS device testing.** All six new
   components must be compiled and eyeballed in the Mac target;
   `PlatformCompat` is the precedent for anything that can't be shared.
7. **Home rebuild could silently drop the paused banner or the weekly-review
   row.** Neither is in the mockup. The paused banner in particular
   (`PausedBanner.swift`) is the only way back from a pause that has silently
   disabled the entire product.

**Open questions**

- **The accent colour itself.** C3 says "pick one"; it doesn't pick. Needs a
  hue that sits with sand and ink in both appearances. (Ananta's call.)
- **Does the greeting stay?** "Good evening." is warm but it's also the kind
  of copy that gets old on the 400th launch, and the app's voice elsewhere is
  plain and declarative. Worth a device-test opinion.
- **Dot-plot window.** The mockup shows 9 AM–7 PM. Fixed window, or derived
  from the day's actual first/last reach? Derived is more honest; fixed is
  more stable to look at. Related: what happens at 40 reaches in one hour —
  cap the column, or shrink the dots?
- **Per-app "14 today" on the home row** is new information architecture: the
  home screen starts reporting rather than just listing. That is consistent
  with "we track reaches, reasons, and times," but it puts a number in front
  of the user every launch. Does that motivate or shame? (This is a product
  question the weekly review deliberately answers one way.)
- **Should dark mode be user-overridable in Settings**, or strictly follow the
  system? Following the system is one fewer setting; an override is one line
  (`preferredColorScheme`) and some users pin apps to dark.
- **Does the mirror screen keep `Charts`?** The dot-plot is hand-rolled; the
  mirror's bar and line charts use Swift Charts. Two chart idioms on adjacent
  screens is a smaller version of the same incoherence problem.

## Implementation Checklist

**Phase 0 — tokens (light values, dark-ready; no visual change except the accent)**

- [x] Add `DesignSystem/Tokens.swift` with private primitives + semantic
      surfaces, text, chart, and layout tokens — plain `Color(hex:)` backings
      for now, but the token *set* is dark-complete (`onInk`, `chartPrimary`,
      `divider` all exist from day one)
- [x] Add the `Font.am*` type scale in text styles
- [x] Replace the seven `private static let`s in `QuickReflectionView.swift:44-50`
      with token references; confirm light mode is pixel-identical
- [x] Replace `.foregroundStyle(.white)` on ink capsules with `Tokens.onInk`
      (3 sites)
- [x] Point `MirrorView`'s chart colours and `Sparkline`'s default at
      `Tokens.chartPrimary` / `chartMuted` instead of `.primary` / `.secondary`
- [x] Accent decision (2026-07-31): deferred, system blue stays for now. No
      `AccentColor` asset yet; when a hue is chosen it lands as the asset plus
      a `Tokens.accent` mirror, with the dark variant arriving in phase 5
- [x] Audit every `Color(hex:` and `.white` / `.black` literal to zero outside
      `Tokens.swift` and `WrappedPalette`
- [x] Add a `WrappedPalette` doc comment stating it is exempt from tokens

**Phase 1 — components**

- [x] `ActionStack` + `.Primary` + `.Secondary`; migrate
      `QuickReflectionView` and `WebReflectionView` onto it
- [x] `Card` (raised surface, `Tokens.cardRadius`, hairline `divider` between
      rows)
- [x] `AppRow` (sand letter-avatar chip, name, trailing count, chevron)
- [x] `StatHeadline` (the sentence-shaped stat; generalize
      `MirrorView.todayHeadline:321-326`)
- [x] `DotPlot` (24-bucket input, accessible summary label)
- [x] `SectionLabel` (replaces the `MirrorView.swift:306-317` header hack)
- [x] Snapshot tests for each component, light + dark

**Phase 2 — home screen**

- [x] Add an all-apps reach count + hourly histogram to `MirrorStats`
      (per-app versions already exist)
- [x] Rebuild `TargetsListView` as `ScrollView` + tokens: date line, greeting,
      `StatHeadline`, `DotPlot`, "Your mirrors" / "Pause all" row, `Card` of
      `AppRow`s
- [x] Carry the paused banner across as a card above the fold
- [x] Carry the weekly-review row across (unviewed dot intact)
- [x] Keep the empty state (`ContentUnavailableView`) working on the new ground
- [x] Move "Pause all" from the toolbar into the section header; keep the
      toolbar's Settings and Export

**Phase 3 — mirror screen**

- [x] Rebuild `MirrorView.content` on `Card` + `SectionLabel` + `StatHeadline`
- [x] Decide and apply one chart idiom (see open questions)
- [x] Keep the lock screen path (`AppLock`) and its no-auto-auth rule intact

**Phase 4 — utility screens inherit, not re-skin**

- [x] Apply `Tokens.surface` as the scroll background and the new accent tint
      to `SettingsView`, `TrackedAppsView`, `TrackedSitesView`,
      `JournalsListView`, `SafariSetupView`, `AppSetupView`, `DiagnosticsView`
- [x] Leave `Form`/`List` structure alone by design; note this in the file
      headers so a future pass doesn't "finish the job"
- [x] `OnboardingFlow` uses the type scale and ground (it's the first
      impression, and it's currently stock)

**Throughout**

- [x] Compile and eyeball every phase in the Mac target
- [x] No em dashes in any new user-facing string

## Validation Checklist

- [x] `grep -rn "Color(hex:" AttentionMirror/` returns hits only in
      `Tokens.swift`, `Color+Hex.swift`, and `WrappedCardFace.swift`
- [x] `grep -rn "\.font(\.system(size:" AttentionMirror/` is down to the
      deliberately-pinned cases, each with a comment saying why
- [x] Phases 0–4: no view outside `Tokens.swift` and `WrappedPalette` names a
      colour literal — the dark-readiness invariant
- [x] Phase 5 only: every token in `Tokens.swift` has both a light and a dark
      value (guaranteed by the initializer signature — verify no `Color(hex:`
      survived as a single-value backing)
- [ ] Phase 5 only: device test in **dark mode**: home → tap app → intercept →
      save → confirmation → mirror, with no white flash at any transition
- [x] Device test at **XXL Dynamic Type** and at the first accessibility size:
      the intercept's prompt, buttons, and confirmation all remain readable and
      nothing is clipped
- [ ] Device test with **Reduce Transparency** on: `GlassControl`'s material
      fallback reads correctly on both grounds
- [ ] Device test with **Reduce Motion** on: the intercept's transitions are
      still suppressed
- [x] The wrapped review still renders its five gradients and exports an
      identical share PNG in both appearances
- [ ] Settings, TrackedApps, and Diagnostics still look like system screens,
      correctly tinted, in both appearances
- [x] The Mac target builds and the reflection panel renders with the tokens
- [x] Snapshot tests cover: intercept × 4 states, home × 3 states
      (empty / normal / paused), and each component — light-only until
      phase 5, which doubles the matrix to both appearances
- [x] `xcodebuild test` passes — in particular `MigrationTests` and
      `DocumentGoldenTests` are untouched by any of this (they must not be:
      this exploration changes no model and no review document)
- [x] VoiceOver: the dot-plot reports a summary sentence, not 23 dots

## References

**Repository**

- `AttentionMirror/Reflection/QuickReflectionView.swift:44-50` — the entire
  custom palette; `:169-193` — the button stack this week's change touched
- `AttentionMirror/DesignSystem/` — `Color+Hex.swift`, `GlassControl.swift`,
  `NumberEmphasis.swift`, `PlatformCompat.swift`
- `AttentionMirror/Targets/TargetsListView.swift:161-192` — the home `List`
  the mockup replaces
- `AttentionMirror/Mirror/MirrorView.swift:306-317` — the section-header hack;
  `:202` — hand-themed chart colours; `:321-326` — the sentence-stat pattern
- `AttentionMirror/Wrapped/WrappedCardFace.swift:19-39, 67` — the exempt
  costume palette and its forced-dark pin
- `AttentionMirror/Wrapped/ShareCardView.swift:31` — the PNG render path
- `AttentionMirror/Targets/PausedBanner.swift` — the accent-tinted card that
  must survive the home rebuild
- `project.yml:4-8` — iOS 17.0 / macOS 14.0 deployment targets
- `docs/explorations/0005_[x]_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md`
  — the "data never renders on glass" rule, the Tufte position, thumb-zone
  layout
- `docs/explorations/0021_[_]_GLASS_FLOATING_COMPOSER_UI.md` — glass tint and
  interactivity knobs
- `docs/explorations/0045` — the wrapped deck as a once-a-week costume

**External**

- [Building a SwiftUI Design System — Part 1: Color](https://www.designsystemscollective.com/building-a-swiftui-design-system-part-1-color-2ea75035e691)
- [SwiftUI Dark Mode — Design Tokens & Theming (2026)](https://theswiftk.it.com/blog/swiftui-dark-mode-design-tokens-guide)
- [SwiftUI Colors: Tips and Best Practices (Bugfender)](https://bugfender.com/blog/swiftui-color/)
- [Appearance Support Without Asset Catalog (Apple Developer Forums)](https://developer.apple.com/forums/thread/739085)
- [Dynamic and Semantic Colors — One Color Becomes Four](https://www.swiftjectivec.com/one-color-becomes-four/)
- [Scaling Custom SwiftUI Fonts With Dynamic Type (Use Your Loaf)](https://useyourloaf.com/blog/scaling-custom-swiftui-fonts-with-dynamic-type/)
- [How to scale custom fonts with Dynamic Type (Sarunw)](https://sarunw.com/posts/swiftui-scale-custom-font-dynamic-type/)
- [How to use Dynamic Type with a custom font (Hacking with Swift)](https://www.hackingwithswift.com/quick-start/swiftui/how-to-use-dynamic-type-with-a-custom-font)
- [Supporting Dynamic Type and Larger Text (Create with Swift)](https://www.createwithswift.com/supporting-dynamic-type-and-larger-text-in-your-app-to-enhance-accessibility/)
- [@Entry macro: custom environment values (Antoine van der Lee)](https://www.avanderlee.com/swiftui/entry-macro-custom-environment-values/)
- [Designing a Scalable App-Wide Theming System in SwiftUI](https://www.sagarunagar.com/blog/app-wide-theming-swiftui)
- [Designing custom UI with Liquid Glass on iOS 26 (Donny Wals)](https://www.donnywals.com/designing-custom-ui-with-liquid-glass-on-ios-26/)
- [Designing iOS 26 Screens with Liquid Glass (MockFlow)](https://mockflow.com/blog/designing-ios-26-screens-with-liquid-glass-design)
- [ColorTokensKit-Swift — LCH/OKLCH token system](https://github.com/metasidd/ColorTokensKit-Swift)

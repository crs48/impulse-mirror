# Ink And Sand Design Tokens App-Wide

## Problem Statement

The app currently speaks four visual languages at once:

1. **QuickReflectionView** (the app intercept) — a bespoke, deliberate design:
   warm off-white canvas `#FBFAF7`, ink `#1D1D1F` text and capsule buttons,
   sand `#ECE5D8` discs, fixed-point default-SF type, no accent color, flat and
   shadow-free. All of it lives in `private static let`s inside one file, is
   light-mode-only, and ignores Dynamic Type.
2. **The main app** (Mirror, Journal, Targets, Settings, Help) — unstyled
   system iOS: stock `List`/`Form` on system grouped backgrounds, rounded
   Dynamic Type, `.bordered`/`.borderedProminent` buttons, and an *accidental*
   system-blue accent (no `AccentColor` asset exists, no root `.tint()`).
3. **Wrapped weekly cards** — six saturated gradients, white rounded type,
   forced dark. Deliberately special ("these six gradients live only here",
   `AttentionMirror/Wrapped/WrappedCardFace.swift`).
4. **WebReflectionView** — the *web* intercept matches the main app's system
   language, not its sibling intercept.

The goal: one language. Direction chosen by Ananta: **iOS defaults as the
foundation** (Dynamic Type, semantic adaptivity, system components, real dark
mode) **with the crisp, friendly warmth of the ink-and-sand intercept spread
app-wide** via shared tokens in `AttentionMirror/DesignSystem/`.

## Executive Summary

Introduce a small token layer — `Theme.swift` in `DesignSystem/` — that
expresses the ink/sand palette as **adaptive semantic colors** (light and dark
variants, warm in both), a **rounded Dynamic Type scale**, a **spacing/radius
scale**, and two **shared button styles**. Add an `AccentColor` asset so the
accent is ink, not accidental blue. Then migrate surfaces outward from the
intercept: QuickReflectionView first (it converts from hard-coded constants to
tokens and gains dark mode + Dynamic Type for free), then the main app's
list/form chrome via a `warmScreen()` modifier, then the odd ducks
(WebReflectionView, PausedBanner, setup views). Wrapped cards stay a sanctioned
exception. No third-party dependencies; everything is plain SwiftUI on the
existing `Color(hex:)` helper.

## Current State In The Repository

**The design system folder** (`AttentionMirror/DesignSystem/`) holds four
files, three of which are single-surface helpers today:

- `Color+Hex.swift` — `Color(hex:)` initializer. Used only by
  QuickReflectionView's palette constants.
- `GlassControl.swift` — Liquid Glass wrapper (iOS 26+) with material
  fallback. Used only by the intercept's circular close buttons and the
  wrapped share bar. "Glass wraps controls, never data."
- `NumberEmphasis.swift` — number emphasis for review prose. Wrapped cards
  only.
- `PlatformCompat.swift` — iOS/macOS shims (`inlineNavigationTitle`,
  `platformBackground`, toolbar placements). The only genuinely shared file;
  used everywhere.

**The de-facto brand spec** lives as privates in
`AttentionMirror/Reflection/QuickReflectionView.swift`:

| Constant | Value | Role |
|---|---|---|
| `ink` | `#1D1D1F` | text, buttons, tint |
| `sand` | `#ECE5D8` | mic discs, soft fills |
| `screenBG` | `#FBFAF7` | full-screen canvas |
| `secondaryLabel` | `#3C3C43 @ 0.55` | muted labels |
| `tertiaryLabel` | `#3C3C43 @ 0.45` | placeholders |
| `cursor` | `#1D1D1F @ 0.60` | caret tint |
| `gutter` | `16pt` | screen margin |

Plus conventions: ink-filled `Capsule` primary buttons at height 50, ghost
text secondaries, flat fills with no shadows, `.snappy(0.2–0.28)` animations,
44pt tap targets.

**What the rest of the app already does right** (and the tokens must keep):
rounded Dynamic Type text styles everywhere, semantic colors, automatic
dark/light, `ContentUnavailableView` empty states, `RoundedRectangle(...,
style: .continuous)` cards, `PlatformCompat` for the Mac target.

**Known divergences to reconcile:**

- QuickReflectionView: fixed point sizes, default-SF design, light-only.
- Accent: system blue by omission; `PausedBanner.swift`,
  `TrackedAppsView.swift`, `SafariSetupView.swift` tint fills with
  `accentColor.opacity(0.12–0.15)` and inherit the blue.
- Corner radii ad hoc: 10 (`DiagnosticsView`), 16 (`PausedBanner`,
  `ReflectionContainer` tip card), 20 (`PauseOptionsSheet`), 24 (wrapped).
- `MirrorView.sectionHeader` is a one-off header style.
- Wrapped gradients use raw `Color(red:green:blue:)` floats instead of
  `Color(hex:)`.

## External Research

- **Never pure black in dark mode.** Guidance converges on warm near-blacks
  around 8–14% lightness for backgrounds; warm casts (brown/amber) read as
  cozy and editorial rather than technical
  ([ColorArchive](https://colorarchive.org/guides/dark-mode-palette-guide/),
  [Designer Daily](https://www.designer-daily.com/stop-using-pure-black-a-designers-guide-to-sophisticated-color-palettes-212090)).
  A warm charcoal like `#1C1917` with soft warm accents is a proven pairing
  ([Devpalettes](https://devpalettes.com/blog/dark-mode-color-guide/)).
- **Dark mode is a system, not an inversion.** Each semantic role gets its own
  dark value; don't flip literals
  ([ColorArchive](https://colorarchive.org/guides/dark-mode-color-design-guide/),
  [UX Design Institute](https://www.uxdesigninstitute.com/blog/dark-mode-design-practical-guide/)).
- **Token practice in SwiftUI.** One source of truth per token, semantic role
  names (canvas/card/ink), light+dark resolved inside the token, and contrast
  checked in CI or review
  ([Chris Eidhof](https://chris.eidhof.nl/post/semantic-colors/),
  [magnuskahr](https://www.magnuskahr.dk/posts/2025/06/swiftui-design-system-considerations-semantic-colors/),
  [theswiftk.it](https://theswiftk.it.com/blog/swiftui-dark-mode-design-tokens-guide),
  [Bugfender](https://bugfender.com/blog/swiftui-color/)).
- Libraries like
  [ColorTokensKit](https://github.com/metasidd/ColorTokensKit-Swift) exist for
  LCH ramp generation, but our palette is six values — a dependency is not
  warranted.

## Key Findings

1. **The vibe is already specified — it just isn't shared.** The intercept
   file is a complete little style guide; the work is extraction and
   generalization, not invention.
2. **Dark mode is the forcing function for tokens.** The moment `#FBFAF7`
   needs a dark twin, hard-coded hexes stop working; every color must become a
   semantic pair. That naturally produces the token layer.
3. **Rounded type should win.** Three of four surfaces (main app, wrapped,
   web intercept) already use `design: .rounded`; it is the "friendly" half of
   "crisp and friendly." The intercept's default-SF is the outlier and its
   fixed sizes break Dynamic Type. Migrating it to rounded text styles unifies
   the app *and* fixes accessibility.
4. **Ink-as-accent keeps the crispness.** The intercept's "no accent colour —
   ink + sand carry everything" rule generalizes app-wide as *ink is the
   accent*: links, prominent buttons, and selected states tint ink (cream in
   dark). Status colors (green "working") stay system semantic.
5. **The warm canvas is the biggest visible change and the fiddliest.**
   `List`/`Form` need `.scrollContentBackground(.hidden)` plus explicit row
   backgrounds to sit on a warm canvas. This is mechanical but touches every
   screen, so it should be one shared modifier, not per-screen copy-paste.

## Options And Tradeoffs

### A. Where do adaptive colors live?

| Option | Pros | Cons |
|---|---|---|
| **A1. Asset catalog colorsets** | System-native; automatic trait tracking; works for `AccentColor` | Values hidden in JSON; awkward diffs; per-color folders |
| **A2. Code-defined dynamic colors** (`UIColor { trait }` / `NSColor(name:dynamicProvider:)` behind a `Color(light:dark:)` helper) | Greppable, one file, reuses `Color(hex:)`, easy to document inline | Needs a small platform shim for the Mac target |
| **A3. Manual `@Environment(\.colorScheme)` branches** | No helpers | Boilerplate at every use site; the anti-pattern the research warns about |

**Choice: A2 for the palette, A1 only for `AccentColor`** (the asset is the
one place the system looks for an app-wide accent, and it reaches surfaces
code can't, like alerts).

### B. What is the accent?

| Option | Pros | Cons |
|---|---|---|
| **B1. Ink as accent** (ink light / warm cream dark) | Crisp, monochrome, matches the intercept spec; nothing competes with content | Interactive affordance is weight/fill, not hue — links must look like links via weight |
| B2. Warm amber pulled from the app icon's glow | Friendly, distinctive, echoes the Dusk Glow icon | A second brand hue to manage; risks "warm soup" with sand; contrast-fragile on warm canvas |
| B3. Keep system blue | Zero work | Cold, generic, clashes with the warm palette; currently an accident, not a decision |

**Choice: B1**, with a single `glow` token (soft amber) reserved for rare
emphasis moments (the unviewed-week dot, the paused banner tint) so warmth can
peek through without becoming a second accent.

### C. How warm does the main app chrome get?

| Option | Pros | Cons |
|---|---|---|
| C1. Keep system grouped backgrounds, only adopt type + accent | Cheapest; zero List/Form fighting | Cool gray chrome kills the vibe; intercept still feels like another app |
| **C2. Warm canvas + warm cards via a shared `warmScreen()`/row-background modifier** | The actual unification; one modifier, applied per screen | Touches every screen; `scrollContentBackground` quirks to verify on the Mac target |
| C3. Full custom chrome (drop List/Form, hand-build cards) | Total control | Abandons iOS defaults — explicitly against the chosen direction |

**Choice: C2.**

### D. What happens to the intercept's typography?

Keep its layout and components, but move fixed sizes to rounded text styles:
25pt semibold prompt → `.title2` rounded semibold (tracking kept at −0.4),
21pt editor → `.title3` rounded, 17pt button labels → `.body` rounded
semibold, 15–16pt minor labels → `.subheadline`/`.callout` rounded. The
intercept becomes the flagship of the shared language instead of a fork.

## Recommendation

Build the token layer, then migrate in four phases (each shippable alone):

```mermaid
flowchart TD
    subgraph tokens [Phase 1 - DesignSystem/Theme.swift]
        C[Color tokens\ncanvas, card, sand, ink,\ninkSecondary, inkTertiary, glow]
        T[Type scale\nrounded text styles]
        M[Metrics\nSpace + Radius scales]
        B[Button styles\ninkCapsule, ghost]
        A[AccentColor asset = ink]
    end
    tokens --> P2[Phase 2\nQuickReflectionView\nadopts tokens: dark mode + Dynamic Type]
    P2 --> P3[Phase 3\nmain app chrome:\nwarmScreen on every List and Form,\nsectionHeader shared, radii on scale]
    P3 --> P4[Phase 4\nodd ducks: WebReflectionView,\nPausedBanner, setup tips, tint fills\nglow instead of accent opacity]
    P4 --> X[Sanctioned exception:\nWrapped gradients unchanged,\nrewritten in Color-hex idiom]
```

### The palette

All warm in both modes; dark values sit in the recommended 8–14% lightness
band with a warm cast. Values below are the starting proposal; final values
get tuned on device.

| Token | Light | Dark | Role |
|---|---|---|---|
| `canvas` | `#FBFAF7` | `#171512` | screen background |
| `card` | `#FFFFFF` | `#211E1A` | list rows, cards, sheets |
| `sand` | `#ECE5D8` | `#2E2A24` | soft fills: discs, chips, tip cards |
| `ink` | `#1D1D1F` | `#F2EFE9` | primary text, primary buttons, tint |
| `inkSecondary` | `#3C3C43 @ 0.55` | `#EBE6DC @ 0.60` | secondary labels |
| `inkTertiary` | `#3C3C43 @ 0.45` | `#EBE6DC @ 0.45` | placeholders |
| `glow` | `#C77A3A` | `#E09454` | rare warm emphasis only |

Contrast spot-checks (WCAG): ink on canvas ≈ 15.9:1 light, ≈ 14.8:1 dark;
white-on-ink button labels ≈ 15:1 light; dark-mode button labels flip to
`canvas`-on-`ink` (dark text on cream) ≈ 13:1. All pass AAA for body text.
`glow` is never used for text on `canvas` without checking (≈ 3.2:1 — large
glyphs and fills only).

### Metrics and components

- `Space`: 4, 8, 12, 16 (= the intercept's gutter), 24, 34.
- `Radius`: 12 (chip), 16 (card), 20 (sheet card), 24 (wrapped). Migrate the
  lone 10 to 12.
- `InkCapsuleButtonStyle` (primary): ink capsule, height 50, `canvas`-colored
  rounded semibold label, pressed state 0.85 opacity.
- `GhostButtonStyle` (secondary): no fill, `inkSecondary` label, height 44+.
- `warmScreen()`: `.scrollContentBackground(.hidden)` +
  `.background(Color.canvas)`; rows get `.listRowBackground(Color.card)`.
- `sectionHeader(_:)` moves from `MirrorView` into `Theme.swift`.
- `GlassControl` unchanged (already the right abstraction; verify glass
  legibility on warm canvas on iOS 26).

## Example Code

```swift
// DesignSystem/Theme.swift (excerpt)

extension Color {
    /// Trait-adaptive color from two hex literals. sRGB.
    init(light: UInt, dark: UInt,
         lightOpacity: Double = 1, darkOpacity: Double = 1) {
        #if os(iOS)
        self.init(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(Color(hex: dark, opacity: darkOpacity))
                : UIColor(Color(hex: light, opacity: lightOpacity))
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(Color(hex: dark, opacity: darkOpacity))
                : NSColor(Color(hex: light, opacity: lightOpacity))
        })
        #endif
    }

    static let canvas       = Color(light: 0xFBFAF7, dark: 0x171512)
    static let card         = Color(light: 0xFFFFFF, dark: 0x211E1A)
    static let sand         = Color(light: 0xECE5D8, dark: 0x2E2A24)
    static let ink          = Color(light: 0x1D1D1F, dark: 0xF2EFE9)
    static let inkSecondary = Color(light: 0x3C3C43, dark: 0xEBE6DC,
                                    lightOpacity: 0.55, darkOpacity: 0.60)
    static let inkTertiary  = Color(light: 0x3C3C43, dark: 0xEBE6DC,
                                    lightOpacity: 0.45, darkOpacity: 0.45)
    static let glow         = Color(light: 0xC77A3A, dark: 0xE09454)
}

/// Primary action: ink capsule, full width, 50pt.
struct InkCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(Color.canvas)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color.ink, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

extension View {
    /// Warm ink-and-sand screen chrome for List/Form screens.
    func warmScreen() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Color.canvas)
            .tint(.ink)
    }
}
```

Usage after migration:

```swift
// QuickReflectionView — before: Self.screenBG / after:
Color.canvas.ignoresSafeArea()

// TargetsListView
List { ... }
    .warmScreen()

// PausedBanner — before: accentColor.opacity(0.12) / after:
RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
    .fill(Color.sand)
```

### Migration order as a dependency graph

```mermaid
flowchart LR
    T[Theme.swift + AccentColor asset] --> Q[QuickReflectionView]
    T --> W[warmScreen modifier]
    W --> H[TargetsListView home]
    W --> MI[MirrorView + sectionHeader]
    W --> FORMS[Settings, TrackedApps,\nTrackedSites, AddTarget, Help]
    T --> WEB[WebReflectionView]
    T --> ODD[PausedBanner, PauseOptionsSheet,\ntip cards, chips]
    Q -.style parity.-> WEB
    T --> WR[Wrapped: hex idiom only,\ngradients untouched]
```

## Risks And Open Questions

- **Mac target.** `scrollContentBackground` and dynamic `NSColor` behave
  differently on macOS; `warmScreen()` may need a `PlatformCompat` shim and
  per-platform QA. The Mac app is secondary but must not regress.
- **`Form` styling limits.** Toggles, pickers, and section headers inside
  `Form` only partially restyle. Acceptable: warm canvas + card rows + ink
  tint gets 90% of the vibe; do not hand-rebuild Form controls.
- **Liquid Glass on warm canvas.** `GlassControl` on `#171512` needs a look on
  an iOS 26 device; the intercept's close button was specifically tuned
  against halos on the light canvas.
- **Exact dark values are proposals.** `#171512`/`#211E1A`/`#2E2A24` must be
  tuned on OLED hardware; the card/canvas separation in dark mode is subtle
  and may need a one-step lift.
- **Keyboard appearance & status bar.** The intercept sheet should adopt
  `.preferredColorScheme`-driven keyboard styling automatically once colors
  are semantic; verify no forced-light remnants.
- **Wrapped share exports** force dark and render offscreen; they must keep
  using literal gradient values, not trait-adaptive tokens (ImageRenderer has
  no trait environment). Keeping them on plain `Color(hex:)` literals avoids
  the trap.
- **Open question:** does the home screen keep its large-title navigation (the
  only one in the app), or does inline-everywhere become part of "crisp"?
- **Open question:** `glow`'s exact hue — sampled from the Dusk Glow icon's
  rim, needs a real sample pass rather than the eyeballed `#C77A3A`.

## Implementation Checklist

Phase 1 — tokens:

- [x] Add `Theme.swift` to `AttentionMirror/DesignSystem/`: `Color(light:dark:)`, the seven color tokens, `Space`, `Radius`, `InkCapsuleButtonStyle`, `GhostButtonStyle`, `warmScreen()`, shared `sectionHeader(_:)`.
- [x] Add `AccentColor.colorset` to `Assets.xcassets` (ink light / cream dark); confirm XcodeGen picks it up and blue disappears from links and toggles.
- [x] Contrast-check every token pair (light and dark) and record ratios in a comment in `Theme.swift`.

Phase 2 — intercept becomes the flagship:

- [ ] Replace QuickReflectionView's six private colors + `gutter` with tokens; delete the privates.
- [ ] Convert its fixed font sizes to rounded Dynamic Type styles; verify layout at the accessibility-XL size.
- [ ] Verify dark mode end-to-end on the intercept (canvas, sand discs, glass close buttons, waveform, keyboard appearance).
- [ ] Align `WebReflectionView` to the same tokens and button styles (ink capsule primary, ghost secondary).

Phase 3 — main app chrome:

- [ ] Apply `warmScreen()` + `card` row backgrounds to `TargetsListView`, `MirrorView`, `JournalsListView`, `SettingsView`, `TrackedAppsView`, `TrackedSitesView`, `AddTargetView`, `AppSetupView`, `SafariSetupView`, `DiagnosticsView`.
- [ ] Move `MirrorView.sectionHeader` into the theme and adopt it on every sectioned screen.
- [ ] Migrate ad-hoc radii to the `Radius` scale.
- [ ] `PauseOptionsSheet` + `PausedBanner`: replace system-grouped and `accentColor.opacity` fills with `card`/`sand`; banner accent → `glow`.
- [ ] Chips and badges (`TrackedAppsView`, `TrackedSitesView`, `SafariSetupView` step circles): `sand` fill + `ink` content.

Phase 4 — sweep and exceptions:

- [ ] Repo-wide grep: no `Color.accentColor`, no bare `.blue`, no orphan `Color(hex:)` outside `Theme.swift`, no `Color(red:green:blue:)` outside `WrappedPalette`.
- [ ] Rewrite `WrappedPalette` gradient stops in `Color(hex:)` idiom (values unchanged); leave forced-dark rendering as is.
- [ ] Mac target pass: `warmScreen()` behavior, dynamic colors, toolbar chrome.

## Validation Checklist

- [ ] Every screen renders correctly in light and dark (device pass, both appearances, done by Ananta on device per repo practice).
- [ ] Dynamic Type at accessibility sizes: intercept, home, settings — no clipped or overlapping text.
- [ ] WCAG: all text-bearing token pairs ≥ 4.5:1; button labels ≥ 4.5:1; recorded in `Theme.swift`.
- [ ] Reduce Transparency and Reduce Motion paths still behave (GlassControl fallback, waveform freeze).
- [ ] Wrapped share export renders identically before/after (gradients untouched, forced dark intact).
- [ ] No stray system blue anywhere (visual sweep + grep).
- [ ] Mac build runs and looks intentional, not broken.

## References

- Repo: `AttentionMirror/Reflection/QuickReflectionView.swift` (the de-facto spec), `AttentionMirror/DesignSystem/` (all four files), `AttentionMirror/Wrapped/WrappedCardFace.swift` (sanctioned exception), design audit in session (2026-07-27).
- [Dark mode palette guide — ColorArchive](https://colorarchive.org/guides/dark-mode-palette-guide/)
- [Dark mode color design: a system, not an inversion — ColorArchive](https://colorarchive.org/guides/dark-mode-color-design-guide/)
- [Stop using pure black — Designer Daily](https://www.designer-daily.com/stop-using-pure-black-a-designers-guide-to-sophisticated-color-palettes-212090)
- [Dark mode color guide — Devpalettes](https://devpalettes.com/blog/dark-mode-color-guide/)
- [Dark mode design guide — UX Design Institute](https://www.uxdesigninstitute.com/blog/dark-mode-design-practical-guide/)
- [Semantic colors and styles — Chris Eidhof](https://chris.eidhof.nl/post/semantic-colors/)
- [SwiftUI design system considerations: semantic colors — magnuskahr](https://www.magnuskahr.dk/posts/2025/06/swiftui-design-system-considerations-semantic-colors/)
- [SwiftUI dark mode design tokens — theswiftk.it](https://theswiftk.it.com/blog/swiftui-dark-mode-design-tokens-guide)
- [SwiftUI colors: tips and best practices — Bugfender](https://bugfender.com/blog/swiftui-color/)
- [ColorTokensKit (considered, not adopted)](https://github.com/metasidd/ColorTokensKit-Swift)

# The Shortcuts Connect Screen: Mechanics Diagram And Accordion Steps

Mockup 38a ("Connect · FINAL"): title, mechanics diagram, accordion steps on
one screen; rows start collapsed. This doc specs the top layer. The per-step
accordion content arrives from Ananta after this layer is agreed.

## Problem Statement

The final onboarding screen — `ShortcutSetupGuide`, also the body of the
add-a-mirror sheet — currently teaches the automation in three prose steps.
The mockup replaces it with a richer screen:

- **Title**: "Connect Reddit via Apple Shortcuts" (per-target, unlike today's
  fixed "Connect It with Apple Shortcuts").
- **Subtitle**: "Impulse Mirror uses Apple Shortcuts to fire when you reach
  for Reddit. Setup will take about a minute." — with "about a minute"
  emphasized (underlined in the mockup).
- **Mechanics diagram**: three icon tiles — *you reach for Reddit* (speech
  bubble), *your mirror asks why* (phone, larger, haloed), *Reddit opens*
  (outward arrow) — with three small dots between each pair. The diagram is
  static **except the dots**, which loop: a color pulse travels left to
  right, tracing the flow through the mirror.
- **"How to connect"**: a card of **six** numbered rows, each an accordion
  that starts collapsed and expands to further detail.
- **Buttons**: unchanged — "Set up later" (secondary) above "Open Shortcuts"
  (primary).

The screen must keep serving both hosts: the end of onboarding, and the
sheet shown after adding a mirror.

## Executive Summary

Rewrite `ShortcutSetupGuide` **in place** — same file, same name, same API
(`target`, `onDone`, `onUntrack`, `chrome`) — so both hosts and 0031's
"exactly one per-app setup surface" rule survive untouched. Three pieces are
net-new:

1. **`ConnectDiagram`** — the three tiles and animated dots. The dots are
   looping ambient motion, which `Motion.swift`'s ruled-out list forbids and
   `OnboardingMotion` is the sole documented exception to ("nothing outside
   `Onboarding/` may call into this file"). The recommendation is to widen
   that exception by one named caller rather than duplicate the machinery:
   the dot curve joins `OnboardingMotion` as a pure `f(t)` (unit-testable,
   like every other loop), and both policy comments gain a line naming the
   connect guide. The dots also have to answer the twinkle precedent — a
   previous "three dots" idea was cut because dots with no relationship to
   the drawing read as noise. These dots have a relationship: they are the
   reach traveling through the mirror, one wave moving left to right across
   both gaps.
2. **An accordion step row** — no `DisclosureGroup` exists anywhere in the
   codebase, and external research says the native one fights custom styling
   (bounce artifacts, chevron ownership, VoiceOver label pitfalls). Build a
   small custom row instead: a `Button` toggling a `@State expandedStep:
   Int?` (one row open at a time), chevron rotating, detail text appearing
   under `Motion.content`. Rows live in a `Card` with `CardDivider`s.
3. **Per-target copy** — title and diagram labels interpolate
   `target.displayName`; the six step titles come from the mockup, details
   are placeholders until Ananta supplies content.

Goldens: two new snapshot cases (collapsed, one-expanded), both appearances,
rendered with a `nil` clock so the dots sit at their resting frame.

## Current State In The Repository

### The screen being replaced

`ImpulseMirror/Help/ShortcutSetupGuide.swift` — deliberately in `Help/`, not
`Onboarding/`, because it is shared (doc comment, `:13-16`). Its API is the
reuse contract both hosts already satisfy:

```swift
enum Chrome { case standalone, underNavigationBar }   // :25-32
let target: Target                                     // :34
var onDone: () -> Void                                 // :36 — fires on BOTH buttons
var onUntrack: (() -> Void)?                           // :38 — nil in onboarding
var chrome: Chrome = .standalone                       // :39
```

- **Onboarding host**: `Onboarding/OnboardingHost.swift:63-68` renders it as
  step `.setup` (the third of three), `chrome: .standalone`, `onDone =
  finish()` (sets `progress.completed`, sends `.onboardingCompleted`).
- **Sheet host**: `Targets/TrackedAppsView.swift:132-148` presents
  `Help/AppSetupView.swift` (a 28-line pass-through to the guide with
  `chrome: .underNavigationBar`) inside a `NavigationStack` that owns the
  title ("Set Up \(app)") and a Close button. The `Chrome` split exists
  because drawing the same header in both places once stacked two titles.
- **Buttons** (`:114-128`): `ActionStack` with `SecondaryAction("Set up
  later", action: onDone)` above `PrimaryAction("Open Shortcuts")`, which
  opens `ShortcutsApp.automationsTab` (`shortcuts://automations`,
  `Core/ShortcutsApp.swift:5-7` — its only call site) then calls `onDone`.
- **Untrack row** (`:92-104`): sheet-only, destructive label plus a caption;
  must survive.
- **Step row** (`:131-153`): 30pt sand circle (`Tokens.chip` / `Tokens.onChip`),
  semibold title, secondary detail, combined into one VoiceOver utterance.

### Shortcuts integration facts that constrain the copy

- The action is `"Reflect Before Opening"`
  (`Intents/ReflectBeforeOpeningIntent.swift:38`); the Swift type name is the
  action's persistent id in every existing automation — the title string may
  be reworded, the type never renamed (`:25-33`).
- The App parameter is titled `"App (required ⚠️)"` (`:55-56`); its unset
  `parameterSummary` tells the user in-Shortcuts to pick the same app as the
  trigger (`:63-69`). Step 6 of the mockup ("Set the app one more time") is
  the on-screen counterpart of that instruction — the "same app, both
  places" teaching from today's step 2 must not be lost.
- iOS offers no API to create a personal automation and no supported deep
  link past the Automations tab (`shortcuts://create-automation` exists but
  is undocumented and deliberately unused). Hand-built steps are the only
  path; that is why this screen exists at all.
- `AutomationVerification.hasFired(targetId:)`
  (`Core/AutomationVerification.swift:16-18`) already knows whether a
  target's automation has ever fired — used today for the "Test" / "✓
  Working" chip in `TrackedAppsView.swift:192-207`, not on this screen.

### Design system inventory

- Colors are semantic-only (`DesignSystem/Tokens.swift`, rule from 0060).
  The mockup's cream tiles are `Tokens.chip` (sand `#ECE5D8`, pinned in both
  appearances) with `Tokens.onChip` icons. There is **no accent color
  asset**; the gold in the mockup's underline and dots has no token today.
  `OnboardingArt.Tint` (`Onboarding/OnboardingArt.swift:65-75`, e.g. `yellow
  0xF3E7C4`, `amber 0xE3D8B9`) is illustration-only — the diagram *is*
  illustration, so tinting its dots from there is defensible; typography is
  not.
- Components to reuse: `ActionStack`/`PrimaryAction`/`SecondaryAction`,
  `Card` + `CardDivider`, `OnboardingScreenHeader` (standalone chrome),
  `SectionLabel` ("How to connect"), `Tokens.Space`, `Motion` +
  `.motion(_:value:)`.
- **No accordion / `DisclosureGroup` anywhere** in `ImpulseMirror/` or
  `ImpulseMirrorMac/` — a collapsible row is net-new.
- Numbered step rows exist twice, unshared (`ShortcutSetupGuide.stepRow` and
  `SafariSetupView.step`). This rewrite replaces the former; the latter
  belongs to a parked feature (0066) and stays as it is.

### Motion policy

- `DesignSystem/Motion.swift:16-18` rules out "looping or ambient motion".
- `Onboarding/OnboardingMotion.swift:6-13` is the sole exception, confined
  by its own doc: "nothing outside `Onboarding/` may call into this file."
- Loops are pure functions of time, never `.repeatForever` — zero uses of
  `.repeatForever`, `.phaseAnimator`, or `.keyframeAnimator` exist. The
  clock is `AmbientTimeline` (`OnboardingMotion.swift:411-434`), whose
  `nil` frame means "still" (Reduce Motion or off-screen) and every curve
  defines its own resting frame.
- The primitives the dots need already exist: `phase(_:duration:delay:)`
  (`:47-51`, the shared-clock/per-element-delay primitive) and
  `stops(_:_:)` (`:55-64`).
- The cautionary tale (`:131-135`): a `twinkle` curve and its three gold
  sparks were cut in 0072 — "three dots with no relationship to the drawing
  read as noise however gently they breathed."

### Testing

- Golden harness: `ImpulseMirrorTests/ComponentSnapshotTests.swift`
  (`snapshot(...)` at `:504`, both appearances always, iOS 26 runtime
  pinned, 0.05% pixel tolerance). No golden exists today for
  `ShortcutSetupGuide` — this rewrite is the moment to add one. `Target` is
  a `@Model`; `OnboardingFlowTests.swift:36-82` shows the in-memory
  container pattern.
- Motion invariants are unit-tested in `OnboardingFlowTests` (`:276-548`) —
  the dot curve should get the same treatment (the pulse actually travels
  left to right).
- Worktree caveat (memory): snapshot goldens need the iOS 26 simulator, and
  keychain-adjacent tests fail in worktrees — run the real suite in the main
  checkout.

## External Research

- **one sec's setup flow** is the closest prior art, and the mockup's six
  steps track its published instructions almost verbatim: create a personal
  automation, choose **App** as the trigger, configure it (run immediately),
  tap **Create New Shortcut**, find the app's action, set the app in the
  action ([one sec setup](https://tutorials.one-sec.app/en/articles/3034626),
  [one-sec.app/setup](https://one-sec.app/setup/)). Confirms the six-step
  granularity matches what the Shortcuts UI actually demands; one sec pairs
  each step with a screenshot, which 0014 already wants for us (out of scope
  here, but the accordion detail slot is where screenshots would live).
- **Opal** documents the same automation dance for its Session shortcuts
  ([Opal FAQ](https://www.opal.so/help/5-ways-to-use-opal-with-shortcuts));
  Apple's own walkthrough is
  [Create a new personal automation](https://support.apple.com/guide/shortcuts/create-a-new-personal-automation-apdfbdbd7123/ios).
- **`DisclosureGroup` pitfalls**: custom styling is possible via
  `DisclosureGroupStyle`, but non-default styles are reported to bounce
  during expand/collapse
  ([Apple forums](https://developer.apple.com/forums/thread/761656),
  [thread 655302](https://developer.apple.com/forums/thread/655302)); the
  chevron and its animation are easier to own outright
  ([Holy Swift](https://holyswift.app/accordion-in-swiftui-disclosuregroup-explorations/),
  [swiftuirecipes](https://swiftuirecipes.com/blog/swiftui-accordion-view)).
  Accessibility: never put `.accessibilityLabel` on the group — it swallows
  the expanded content
  ([CVS a11y techniques](https://github.com/cvs-health/ios-swiftui-accessibility-techniques/blob/main/iOSswiftUIa11yTechniques/Documentation/Accordions.md));
  the row header should be a button exposing expanded/collapsed state, and
  the detail should remain ordinary readable content.
- **HIG onboarding**
  ([Apple HIG](https://developer.apple.com/design/human-interface-guidelines/onboarding)):
  teach by doing, keep required reading minimal — collapsed-by-default rows
  are aligned with this; the top layer reads in five seconds and detail is
  opt-in.

## Key Findings

1. **The reuse contract is already right.** Both hosts agree on `target`,
   `onDone`, `onUntrack`, `chrome`. Rewriting the body behind the same API
   touches neither host nor `AppSetupView`. The `Chrome` enum is
   load-bearing (stacked-titles bug) and the mockup's title moves per-target
   anyway, which the sheet's navigation title already is.
2. **The dots need a policy amendment, not new machinery.** Everything the
   animation needs exists (`AmbientTimeline`, `phase`, `stops`); what does
   not exist is permission. Both `Motion.swift`'s ruled-out list and
   `OnboardingMotion`'s "nothing outside `Onboarding/`" line must gain a
   named second exception, and the twinkle post-mortem gives the test the
   dots must pass: they must read as *the reach moving through the mirror*,
   not decoration. One wave, left to right, across both gaps.
3. **Custom accordion beats `DisclosureGroup`.** Net-new either way; the
   native control brings styling fights and a11y traps for no gain on six
   static rows.
4. **The mockup's gold has no token.** Tiles and dot resting color map
   cleanly to `Tokens.chip`; the traveling pulse and the subtitle underline
   want something warmer. The diagram may draw from `OnboardingArt.Tint`
   (illustration); the underline may not (typography) — see Options E.
5. **Six steps is the honest granularity.** Today's three steps compress
   what the Shortcuts UI actually presents; one sec's support flow and the
   mockup agree on six. The "same app, both places" teaching relocates into
   step 6's detail.
6. **Title Case holds.** "Connect \(app) via Apple Shortcuts" follows the
   existing rule (short prepositions lowercase, `ShortcutSetupGuide.swift:49-53`).
   And per the copy rule, no em dashes anywhere in the new strings.
7. **This is not the live-verification screen.** 0072's open checkbox is the
   deferred "now open Reddit and watch it fire" step. This redesign is
   adjacent but distinct; the diagram's middle tile is an obvious future
   home for a verified state (via `AutomationVerification`), noted as an
   open question, not scope.

## Options And Tradeoffs

### A. Where the new body lives

| Option | Tradeoff |
|---|---|
| **A1. Rewrite `ShortcutSetupGuide` in place (recommended)** | Zero host churn, 0031's rule intact, history stays in one file. |
| A2. New view, point both hosts at it | Same outcome, more diff, invites the sheet to lag behind. |
| A3. New view for onboarding only | Violates 0031/0072 outright — the two surfaces drift. Rejected. |

### B. Accordion mechanism

| Option | Tradeoff |
|---|---|
| B1. `DisclosureGroup` + custom `DisclosureGroupStyle` | Free chevron and state, but documented bounce artifacts under custom styles, and a11y label traps. Fighting the default costs more than owning it. |
| **B2. Custom row: `Button` header + conditional detail (recommended)** | ~40 lines, full control of chevron, spacing, dividers, and VoiceOver. Uses `Motion.content` like every other state change. |
| B3. `List` with expandable rows | Wrong container — the screen is a `ScrollView` with a card, not a table. |

### C. Expansion policy

| Option | Tradeoff |
|---|---|
| **C1. One row open at a time (`expandedStep: Int?`) (recommended)** | Matches "accordion" literally; the open row is always the current step, the card stays short, and returning from the Shortcuts app to a one-open card preserves orientation. Tapping the open row closes it. |
| C2. Independent toggles (`Set<Int>`) | Lets a user compare two steps, but a fully-expanded card is a wall of text — the thing this design exists to kill. |

Rows start collapsed in both hosts (mockup annotation). No persistence of
expansion state; it is per-presentation UI state, not app state.

### D. The dots: ownership and shape

| Option | Tradeoff |
|---|---|
| **D1. Curve in `OnboardingMotion`, clock via `AmbientTimeline`, policy comments amended (recommended)** | One motion vocabulary, unit-testable like every other loop, resting frame for free. Requires editing two doc comments to name the connect guide as the second sanctioned caller. |
| D2. Duplicate a private clock + curve inside the guide | No policy edit, but two `TimelineView` loops to keep honest, and the confinement comment becomes silently false anyway the moment similar code exists elsewhere. |
| D3. SwiftUI `.repeatForever` per dot | The exact pile of drifting `.delay` state `OnboardingMotion.swift:15-27` was written to avoid. Rejected. |

Shape: six dots (two gaps of three), **one wave** with per-dot delays from
`phase()`, period ~2.4s, traveling left to right so the pulse exits toward
"\(app) opens". Resting frame (`nil` clock, Reduce Motion, snapshot tests):
all dots at the muted resting color — the mockup's own static frame.

### E. The "about a minute" emphasis

| Option | Tradeoff |
|---|---|
| **E1. Semibold, no underline (recommended)** | In-system: emphasis without introducing a typography color the token set lacks. |
| E2. `.underline(color:)` with a warm token | Faithful to the mockup, but the gold has no `Tokens` slot and `OnboardingArt.Tint` is illustration-only; minting a semantic token for one underline is heavy. |
| E3. Underline in `Tokens.textSecondary` | Legal but reads as a link that goes nowhere. |

If Ananta wants the literal gold underline, the cost is one new semantic
token pair in `Tokens.swift` (light/dark), decided there, not inline.

## Recommendation

Rewrite `ShortcutSetupGuide.swift` behind its existing API. New structure,
top to bottom (standalone chrome; under a bar the header collapses to the
subtitle exactly as today):

1. `OnboardingScreenHeader(title: "Connect \(app) via Apple Shortcuts",
   subtitle: ...)` — subtitle: "Impulse Mirror uses Apple Shortcuts to fire
   when you reach for \(app). Setup will take about a minute." with "about a
   minute" semibold.
2. `ConnectDiagram(app:)` — private view in the same file: three tiles
   (speech bubble in a `Tokens.chip` rounded square; phone in a larger
   `Circle` with a flat halo ring, per the mockup's emphasis on the mirror;
   outward arrow in a rounded square), captions in `.amCaption` /
   `Tokens.textSecondary` ("you reach for \(app)", "your mirror asks why",
   "\(app) opens"), dot groups between. Halo is a concentric fill, not a
   blur or glow (house rule: softness is foreign material). One combined
   accessibility element: "You reach for \(app). Your mirror asks why.
   \(app) opens." Dots `accessibilityHidden`.
3. `SectionLabel("How to connect")`.
4. `Card` of six `AccordionStepRow`s separated by `CardDivider`s, driven by
   `@State expandedStep: Int?` (starts `nil`). Step titles from the mockup;
   details placeholder pending content:
   1. Create an automation in the Automation tab
   2. Select "App" as the trigger
   3. Configure the automation
   4. Tap "Create New Shortcut"
   5. Find "Reflect Before Opening"
   6. Set the app one more time
5. Untrack row (sheet only), unchanged.
6. `ActionStack`: "Set up later" / "Open Shortcuts". (Revised on device,
   2026-08-21: "Open Shortcuts" opens the bare `shortcuts://` scheme, which
   preserves the user's place in Shortcuts where the Automations deep link
   reset it, and it no longer calls `onDone` — finishing on the way out is
   how the instructions vanished mid-build. The secondary is the only exit,
   reading "Set up later" before the hop and "Done" after.)

The dot curve joins `OnboardingMotion` as `connectDot(_:index:of:)`; the
clock is `AmbientTimeline(isAnimating: !reduceMotion)`. Both policy
comments (`Motion.swift` ruled-out list, `OnboardingMotion` confinement
line) gain one sentence naming the connect guide.

```mermaid
flowchart TD
    OH["OnboardingHost step .setup<br/>chrome: .standalone, onUntrack: nil"] --> G
    TAV["TrackedAppsView sheet<br/>NavigationStack + Close"] --> ASV["AppSetupView (pass-through)"]
    ASV -->|"chrome: .underNavigationBar<br/>onUntrack: prune + save"| G
    G["ShortcutSetupGuide (rewritten body, same API)"]
    G --> HDR["Header (standalone only)"]
    G --> DIA["ConnectDiagram<br/>tiles static, dots f(t)"]
    G --> ACC["Card: 6 × AccordionStepRow<br/>expandedStep: Int?"]
    G --> UNT["Untrack row (sheet only)"]
    G --> ACT["ActionStack: Set up later / Open Shortcuts"]
    DIA -.clock.- AT["AmbientTimeline"]
    DIA -.curve.- OM["OnboardingMotion.connectDot<br/>(policy comment amended)"]
```

```mermaid
stateDiagram-v2
    [*] --> AllCollapsed : screen appears
    AllCollapsed --> RowNOpen : tap row N
    RowNOpen --> AllCollapsed : tap row N again
    RowNOpen --> RowMOpen : tap row M (N closes)
    RowMOpen --> RowNOpen : tap row N (M closes)
    note right of RowNOpen : Motion.content drives\nexpand and chevron
```

## Example Code

The dot curve, in `OnboardingMotion`'s idiom (pure, testable, resting frame):

```swift
/// The connect diagram's traveling pulse (0078): one wave crossing all
/// `count` dots left to right, so the reach reads as moving through the
/// mirror. Still: every dot at the resting value.
static func connectDot(_ elapsed: Double?, index: Int, of count: Int) -> Double {
    let resting = 0.35
    guard let elapsed, count > 0 else { return resting }
    let period = 2.4
    let lag = period / Double(count + 2)   // wave clears the row, then a beat of quiet
    let p = phase(elapsed, duration: period, delay: -Double(index) * lag)
    let pulse = stops(p, [(at: 0.0, value: 0), (at: 0.10, value: 1),
                          (at: 0.28, value: 0), (at: 1.0, value: 0)])
    return resting + (1 - resting) * pulse
}
```

The dots, inside `ConnectDiagram`:

```swift
AmbientTimeline(isAnimating: !reduceMotion) { t in
    HStack(spacing: Tokens.Space.s) {
        ForEach(0..<3, id: \.self) { i in
            let value = OnboardingMotion.connectDot(t, index: gapOffset + i, of: 6)
            Circle()
                .fill(Tokens.onChip)
                .frame(width: 5, height: 5)
                .opacity(value)
        }
    }
}
.accessibilityHidden(true)
```

The accordion row (B2):

```swift
struct AccordionStepRow: View {
    let number: Int
    let title: String
    let detail: String            // content TBD; markdown-capable Text
    @Binding var expandedStep: Int?

    private var isExpanded: Bool { expandedStep == number }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(Motion.content) {
                    expandedStep = isExpanded ? nil : number
                }
            } label: {
                HStack(alignment: .center, spacing: Tokens.Space.m) {
                    Text("\(number)")
                        .font(.amLabel)
                        .foregroundStyle(Tokens.onChip)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Tokens.chip))
                    Text(title)
                        .font(.amBody.weight(.semibold))
                        .foregroundStyle(Tokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.amCaption.weight(.semibold))
                        .foregroundStyle(Tokens.textTertiary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Step \(number). \(title)")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Collapses the details."
                                          : "Expands the details.")
            if isExpanded {
                Text(.init(detail))
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 30 + Tokens.Space.m)
                    .padding(.top, Tokens.Space.xs)
            }
        }
        .padding(.vertical, Tokens.Space.m)
    }
}
```

Note the a11y shape: label on the *button*, not the row container, so the
expanded detail stays independently readable (the `DisclosureGroup` trap
from the CVS guide, avoided by construction).

## Risks And Open Questions

- **Accordion content is pending.** The six detail bodies (and whether any
  carry imagery — 0014's screenshot ambition would slot exactly here) come
  from Ananta next. The row API should accept markdown `String` now and not
  paint itself into a text-only corner if screenshots arrive later.
- **The policy amendment is Ananta's to bless.** The mockup specs the
  animation, so the intent is clear, but the two motion doc comments are
  decision records; amending them should be an explicit, visible part of the
  PR, not a drive-by.
- **Do the dots pass the twinkle test on device?** The wave design is
  arithmetic; whether it *reads* as flow is an on-device judgment. The
  fallback that keeps the mockup intact is static dots (the resting frame is
  the mockup's own drawing).
- **Screen length on small devices.** Header + diagram + six rows + buttons
  will scroll on an SE; the `safeAreaInset` button treatment already handles
  occlusion, but the diagram's captions at accessibility type sizes may need
  a vertical fallback or tighter captions. Check `AX5` in the harness's
  Dynamic Type variants.
- **Verification state, later.** Should the middle tile (or a row under the
  card) someday reflect `AutomationVerification.hasFired`? That is 0072's
  deferred live-verification screen knocking. Out of scope; the diagram
  should not preclude it.
- **The underline.** E1 (semibold) diverges from the mockup's gold
  underline; if fidelity wins, a new token pair is the cost.
- **Step 6 must keep the hard teaching.** "Same app, both places" is the
  single highest-failure detail (0031's on-device findings); its detail text
  and the in-Shortcuts `parameterSummary` should say the same thing.

## Implementation Checklist

- [x] Rewrite `ShortcutSetupGuide.swift` body behind the unchanged API
      (title per-target, subtitle with semibold "about a minute", diagram,
      section label, accordion card, untrack row, `ActionStack`).
- [x] Add `ConnectDiagram` (private, same file): tiles, captions, dot
      groups, combined accessibility element, dots hidden.
- [x] Add `OnboardingMotion.connectDot(_:index:of:)` and amend the two
      policy comments (`Motion.swift` ruled-out list,
      `OnboardingMotion.swift` confinement line) to name the connect guide.
- [x] Add `AccordionStepRow` with `expandedStep: Int?` single-open behavior,
      `Motion.content` animation, button-level a11y label/value/hint.
- [x] Thread `@Environment(\.accessibilityReduceMotion)` into
      `AmbientTimeline(isAnimating:)`.
- [x] Placeholder detail strings for the six steps; wire for markdown.
- [ ] Verify both hosts render correctly (standalone and under-bar chrome;
      untrack row only in the sheet; no stacked titles).
- [x] Unit test the dot curve in `OnboardingFlowTests`: pulse peaks strictly
      left to right within a cycle; resting frame at `nil`.
- [ ] Golden tests in `ComponentSnapshotTests`: `connect-guide` (collapsed)
      and `connect-guide-expanded` (one row open), width 390 with a height,
      in-memory `Target` per `OnboardingFlowTests.swift:36-82`, static
      clock; record on the iOS 26 simulator from the main checkout.
- [x] Fill in the accordion content when Ananta supplies it (separate pass).

## Validation Checklist

- [ ] Onboarding: carousel → picker → connect screen shows the new layout;
      "Open Shortcuts" foregrounds Shortcuts without resetting its place
      and returns to a still-standing guide; the secondary ("Set up later"
      / "Done") is what finishes
      onboarding into `TargetsListView`.
- [ ] Add-a-mirror sheet: same body under the navigation title, Close works,
      untrack row present and functional, no doubled title or spacing.
- [ ] Rows start collapsed in both hosts; opening row M closes row N;
      tapping the open row closes it.
- [ ] Dots: one pulse traveling left to right; perfectly still under Reduce
      Motion and in snapshots; no drift after minutes on screen (by
      construction, but eyeball it).
- [ ] VoiceOver: diagram is one utterance; each row announces "Step N,
      title, collapsed/expanded"; expanded detail readable as its own
      element.
- [ ] Goldens pass light and dark; existing goldens unaffected.
- [ ] Device test by Ananta before anything merges (house rule).

## Device Feedback Round One (2026-08-24)

Four findings from Ananta's on-device pass. Three are resolved in code; the
fourth is specced below and awaits a go.

1. **Tapping a working mirror reopened the instructions.** Resolved: the
   catalog decides at tap time on `AutomationVerification.hasFired`. A fired
   mirror opens `MirrorManageView` (new, in `Help/AppSetupView.swift`) — a
   medium-detent sheet with the connected confirmation and the shared
   `UntrackRow` — while everything else opens setup. The third state the
   feedback floated (existing-but-never-fired vs brand new) is deliberately
   NOT split yet: both need the same instructions, and the only difference
   worth making is a copy acknowledgment ("doesn't look connected yet"),
   which can ride along with the test step below.
2. **Footer overlapped content.** Resolved: the guide's `ActionStack` inset
   is now opaque (`Tokens.surface`) with a small top step — the accordion
   made this the first screen long enough to scroll beneath its buttons.
3. **A test step.** Specced below, not built.
4. **The sheet felt unheld while flipping accordion rows.** Resolved: setup
   now presents as a full-screen cover (`compatFullScreenCover` — the Mac
   falls back to a sheet), so the one setup surface presents the same way
   onboarding does. The manage sheet stays a sheet: it is a glance, and the
   catalog staying visible behind it says "nothing left to do".

### The test step, specced

**Goal.** Close the loop 0072 deferred: prove the automation works before
the user leaves the connect screen, using the machinery that already exists
(`AutomationVerification.hasFired`, stamped inside
`ReflectBeforeOpeningIntent.perform`).

**Mechanic.** A "Test Your Mirror" affordance on the connect screen (below
the how-to card; shown once the user has opened Shortcuts at least once, or
always — TBD). Tapping it deep-links into the target app via its
`urlScheme`. The automation fires, the mirror appears over the target — the
user *sees it work*, which no in-app checkmark can match. When they return
(the guide survives the round trip since the `onDone` fix), the screen
notices `hasFired` and swaps to a connected state: the seal, and the
secondary reading "Done".

**The one subtle bit.** The intercept's own "Continue to \(app)" stamps
`RetriggerGuard` before deep-linking, precisely so the echo re-fire is
swallowed. The test must do the **opposite** — deep-link without stamping —
because the re-fire is the point. This is why the test cannot simply reuse
`QuickReflectionView.openTarget()`; what it should reuse is the launcher
underneath it (`launch(_:completion:)`, which routes `https` entries through
`.universalLinksOnly` — Grok has no scheme). That means extracting the
launcher into a shared helper, with the failed-open path surfacing inline on
the connect screen ("\(app) didn't open. Is it installed?") rather than
silently doing nothing — the exact failure 0061 fixed on the intercept.

```mermaid
stateDiagram-v2
    [*] --> Setup : never fired
    Setup --> Shortcuts : Open Shortcuts (bare scheme)
    Shortcuts --> Setup : return, guide standing
    Setup --> TargetApp : Test Your Mirror (no RetriggerGuard stamp)
    TargetApp --> Mirror : automation fires, hasFired recorded
    Mirror --> Setup : return
    Setup --> Connected : hasFired now true (checked on scenePhase active)
    Connected --> [*] : Done
```

**Refined with Ananta, 2026-08-24 — the failure-mode matrix.** The test is
step 7 in the accordion: detail copy plus an inline button that deep-links
into \(app) WITHOUT stamping `RetriggerGuard`, then lets the ordinary
interception run and the user continue into the app. Four outcomes, rendered
in the row when the user returns (checked on `scenePhase` active):

| What happened | Observable | Row says |
|---|---|---|
| Automation fired for \(app) | `hasFired(target)` flips | Working — and the screen's own connected flip |
| Fired for the WRONG app (action's App field = B) | a firing since test start for a different id — needs a timestamped `AutomationVerification.lastFiring` | "Fired for B instead. Set App to \(app). Same app, both places." |
| Nothing fired (no automation, wrong trigger app, or Run After Confirmation) | no firing since test start | Generic guidance: automation exists, app is \(app) in both places, Run Immediately |
| Deep link failed (not installed, dead scheme) | launcher completion false, immediately | "\(app) didn't open. Is it installed?" |

Two cases resolve themselves and need nothing: "Ask Each Time" (iOS shows
its own picker at fire time and routes correctly), and an EMPTY App field —
which is deliberately valid (`parameterSummary`'s `hasNoValue` branch keeps
it nil precisely so it does not default to Ask Each Time) and already
foregrounds the dedicated incomplete-setup screen from `perform()`'s
nil-target branch, a better diagnosis at fire time than anything the
connect screen could say on return. Optionally the nil branch could record
its firing so the return copy matches; skipped for now.

**Open questions before building:**

- **The test creates a real `Reach`.** The user reaches (deliberately) for
  the app, the mirror asks why, and whatever they do lands in the log and
  the counts. Is one self-inflicted reach acceptable noise, or does the
  test need a marker? A marker touches the data model (a surface case or a
  flag), which is a schema conversation (0065 rules). Recommendation:
  accept the noise — it is a real firing of the real pipeline, and a test
  that exercises a special path proves the special path.
- **Where the user lands after reflecting.** The intercept's exits go to
  the target app or the mirror, not back to the connect screen. For the
  add-a-mirror cover that is probably fine (the cover is still standing
  underneath); for onboarding, finishing the test lands the user in the
  target app — and onboarding completes on their next return via "Done".
  Verify that walk feels right on device before shipping it.
- **Whether the manage state and the test share the connected copy** — the
  seal + "\(app) is connected" should probably be one component once both
  exist.

## References

- Mockup 38a "Connect · FINAL" (this doc's prompt); shipped predecessor
  mock: `docs/design/onboarding-mocks/06-connect-shortcuts.png`.
- `ImpulseMirror/Help/ShortcutSetupGuide.swift`,
  `ImpulseMirror/Help/AppSetupView.swift`,
  `ImpulseMirror/Onboarding/OnboardingHost.swift`,
  `ImpulseMirror/Targets/TrackedAppsView.swift:132-148`,
  `ImpulseMirror/Core/ShortcutsApp.swift`,
  `ImpulseMirror/Core/AutomationVerification.swift`,
  `ImpulseMirror/Intents/ReflectBeforeOpeningIntent.swift`,
  `ImpulseMirror/DesignSystem/Tokens.swift`,
  `ImpulseMirror/DesignSystem/Motion.swift`,
  `ImpulseMirror/Onboarding/OnboardingMotion.swift`,
  `ImpulseMirrorTests/ComponentSnapshotTests.swift`,
  `ImpulseMirrorTests/OnboardingFlowTests.swift`.
- Explorations: 0072 (onboarding; §D is the decision record for this
  screen), 0031 (one setup surface; same-app teaching), 0014 (screenshots
  and troubleshooting ambition), 0013 (why per-app automations), 0064 (why
  exactly one action), 0060 (tokens), 0069-cited motion vocabulary.
- External: [one sec setup](https://tutorials.one-sec.app/en/articles/3034626)
  · [one-sec.app/setup](https://one-sec.app/setup/)
  · [Opal + Shortcuts](https://www.opal.so/help/5-ways-to-use-opal-with-shortcuts)
  · [Apple: create a personal automation](https://support.apple.com/guide/shortcuts/create-a-new-personal-automation-apdfbdbd7123/ios)
  · [HIG: Onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding)
  · [DisclosureGroup bounce (forums)](https://developer.apple.com/forums/thread/761656)
  · [DisclosureGroup animation (forums)](https://developer.apple.com/forums/thread/655302)
  · [Holy Swift: accordion explorations](https://holyswift.app/accordion-in-swiftui-disclosuregroup-explorations/)
  · [swiftuirecipes: accordion](https://swiftuirecipes.com/blog/swiftui-accordion-view)
  · [CVS iOS a11y: accordions](https://github.com/cvs-health/ios-swiftui-accessibility-techniques/blob/main/iOSswiftUIa11yTechniques/Documentation/Accordions.md)

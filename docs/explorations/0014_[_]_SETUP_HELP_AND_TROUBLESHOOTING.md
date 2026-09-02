# Attention Mirror — Setup Help: Screenshots, Troubleshooting & Shareable Shortcuts

> **Status:** Exploration. Two setup-friction ideas, one theme: (1) make setup
> **visual** (annotated screenshots of the Shortcuts UI) and add **in-app
> troubleshooting** for when it won't work; (2) can we **share a shortcut via an
> iCloud link** for one-click install instead of the manual steps? Extends the
> setup flow in [0009](0009_%5Bx%5D_MVP_BUILD_SPEC.md)/[0011](0011_%5Bx%5D_ONBOARDING_FLOW.md)
> and the multi-app simplification in [0013](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md).

## Problem Statement

Setup is the product's #1 risk (0001): the user has to build a Shortcuts
automation, and today we explain it as a **wall of text** (steps 1–7 in
[`SetupAutomationView`](../../AttentionMirror/Targets/SetupAutomationView.swift) and
[`OnboardingFlow`](../../AttentionMirror/Onboarding/OnboardingFlow.swift)). Two
asks:

1. **Help users who get stuck.** When the automation doesn't fire, we currently
   give them nothing but the same text. We need **troubleshooting** — ideally the
   app diagnosing *what* went wrong and telling them how to fix it.
2. **Make it visual.** Replace the text list with **screenshots of the Shortcuts
   UI** — where the dials are, what to tap. ("Find some online to start, then make
   our own.")
3. **One-click install?** Maybe **share a shortcut via an iCloud link** so people
   just tap to download/install it instead of configuring by hand.

The decisive constraint: **iCloud links share *shortcuts* (action sequences), not
*automations*.** The "when app opens" trigger is a personal automation, which iOS
**cannot export or import** — so a one-click link can't deliver the part that's
actually hard. And our "action" is already a **single App Intent** that
auto-appears in Shortcuts (0009), so there's almost nothing to share anyway.

> **2026-08 note:** 0088 is the mechanism deep-dive behind this verdict — the
> CloudKit record format, the signing pipeline, the per-app-link variant, and
> the final closure (links ditched; the salvageable kernel became 0089).

## Executive Summary

- **iCloud one-click install won't remove the friction — be honest about it.** You
  can share a *shortcut* via `https://www.icloud.com/shortcuts/<id>`, but you
  **cannot share a personal automation** (the app-open trigger). Since our action
  is one auto-registered App Intent, an iCloud link would hand the user a shortcut
  that *still* needs them to create the automation manually. **Net benefit ≈ zero**
  for the hard part. Don't build it as the primary path; at most offer a prebuilt
  shortcut to shave one step, clearly labeled.
- **The real wins are visual setup + smart troubleshooting + 0013's single
  multi-app automation.** Fewer steps to get wrong (one automation, 0013),
  pictures instead of prose, and an in-app diagnostician for when it still breaks.
- **Make our own screenshots; don't reuse others'.** Scraping other apps' or
  Apple's UI images is a copyright/quality/staleness risk. Capture the real flow
  ourselves on a **device** (the Simulator can't run app-open automations), pair
  each shot with a **concise caption** (accessibility + a text fallback — never
  screenshot-only), and reuse the same assets on the landing site (0010) and in
  onboarding (0011).
- **Troubleshooting should self-diagnose, then branch.** The app already knows two
  powerful facts: **did the intent ever fire?** (`AutomationVerification.hasFired`)
  and **is the target's URL scheme openable?** (`canOpenURL`). From those we can
  route most failures automatically: *never fired* → automation problem; *fired but
  didn't return* → URL-scheme problem; *a banner appeared first* → "Ask Before
  Running" still on; *it looped* → needs the cooldown (0013). Add a "Test it now"
  live check and an escape hatch (open a GitHub issue with copyable, PII-free
  diagnostics).
- **Format for the visuals: annotated stills as the durable base, an optional
  short muted screen-recording (GIF) for the full flow.** Stills are lighter,
  localizable, and accessible; a GIF is clearest but heavier and ages with the iOS
  UI. Version them and keep a recapture note.

## Current State In The Repository

- [`SetupAutomationView.swift`](../../AttentionMirror/Targets/SetupAutomationView.swift)
  + [`OnboardingFlow.swift`](../../AttentionMirror/Onboarding/OnboardingFlow.swift)
  — text-only steps 1–7; a single "Open Shortcuts" (`shortcuts://`) button; no
  images, no troubleshooting beyond the steps.
- [`AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift)
  — `hasFired(targetId:)` already tells us whether the automation ever ran — the
  backbone of self-diagnosis.
- [`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift) +
  `Info.plist` `LSApplicationQueriesSchemes` (0009) — lets us `canOpenURL` the
  target scheme to diagnose deep-link-back failures.
- [`ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift)
  — our whole "action" is this one App Intent (auto-surfaced via
  `AppShortcutsProvider`); there is no multi-step shortcut worth sharing.
- 0011's onboarding already has a `LiveTestStep` ("open it now" + fire detection) —
  the natural anchor for "Test it now" in troubleshooting.
- No `Help/` or screenshot assets exist yet.

Proposed additions:

```
AttentionMirror/
  Help/
    SetupGuide.swift          # screenshot + caption carousel (reused in onboarding)
    Troubleshooter.swift      # symptom → self-diagnosis → fix
    Diagnostics.swift         # hasFired, scheme check, iOS version → copyable report
  Resources/SetupShots/       # our own annotated screenshots (+ optional .gif)
```

## External Research

> Web search was degraded while writing; the load-bearing facts below are
> well-established iOS Shortcuts behavior (and consistent with 0001/0011/0013).

- **iCloud sharing covers shortcuts, not automations.** A shortcut can be shared
  via **Share → Copy iCloud Link** (`icloud.com/shortcuts/<uuid>`); recipients open
  it, see a preview, and tap **Add Shortcut** (iOS signs shared shortcuts and shows
  a details screen). **Personal automations cannot be exported or imported** —
  there's no share or link for the "when app is opened" trigger ([Apple — Shortcuts
  User Guide](https://support.apple.com/guide/shortcuts/welcome/ios)). This matches
  0011's finding that there's *no API to create the automation*.
- **`shortcuts://import-shortcut?url=…&name=…`** can import a shortcut from a URL —
  still a *shortcut*, not an automation.
- **Our action is already one App Intent** auto-listed in Shortcuts via
  `AppShortcutsProvider` (0009) — so there's effectively no action to "install."
- **Simulator limitation:** the iOS Simulator's Shortcuts app doesn't run app-open
  automations, so authentic setup screenshots/recordings must come from a **real
  device** (consistent with the device-only validation throughout 0009/0011/0013).
- **Prior art:** blocker/focus apps (one sec, Opal) lean on **screenshot
  walkthroughs** of the Shortcuts UI for exactly this; the pattern is universal
  because the automation step is unavoidable.

## Key Findings

1. **iCloud-share is a tempting dead end for *our* case.** The shareable half
   (the action) is already trivial; the hard half (the automation) is unshareable.
   It would create false hope and link-maintenance overhead for ~no gain.
2. **Visuals + troubleshooting + 0013's single automation are where the wins are.**
3. **We can self-diagnose most failures** from `hasFired` + `canOpenURL`, turning
   "it doesn't work" into a specific, actionable fix.
4. **Make our own, captioned screenshots** — legal/quality/staleness reasons — and
   never make setup screenshot-*only* (accessibility).
5. **Capture on device** (Simulator can't), and reuse the assets across app +
   onboarding + site (0010/0011).
6. **A prebuilt shortcut is at best a one-step shave**, worth offering only if it's
   genuinely simpler than searching the one-tap action — usually it isn't.

## Options And Tradeoffs

### Does iCloud sharing actually help?

```mermaid
flowchart TD
    Want["One-click install via iCloud link?"] --> Q{What needs installing?}
    Q --> Action["The action (run our intent)"]
    Q --> Auto["The trigger (when app opens)"]
    Action --> A1["Shareable via iCloud ✅ — but it's already a 1-tap App Intent (0009)"]
    Auto --> A2["NOT shareable ❌ — personal automations can't be exported"]
    A1 --> Verdict
    A2 --> Verdict["Net: link can't deliver the hard part → minimal benefit"]
    style A2 fill:#ffd6d6,stroke:#c62828
    style Verdict fill:#fff3cd,stroke:#f9a825
```

| Setup approach | Removes the manual automation? | Effort | Verdict |
|---|---|---|---|
| **Visual (screenshots) + troubleshooting** | no (clarifies it) | medium (our assets) | **Adopt** |
| **Single multi-app automation (0013)** | reduces N→1 | low | **Adopt (pairs)** |
| iCloud-shared shortcut (one-click) | **no** (action only) | medium + link upkeep | **Skip / optional shave** |
| Family Controls "Firm Mode" (0001) | yes (no Shortcuts) | high (entitlement; weak prompt) | roadmap (different tradeoff) |

### Screenshot format

| Option | Clarity | Weight | A11y | Staleness | Verdict |
|---|---|---|---|---|---|
| **Annotated stills + captions** | high | light | ✅ alt + text fallback | easy to update piecemeal | **base** |
| Short muted screen-recording (GIF) | highest | heavy | needs text fallback | recapture on UI change | **optional add** |
| Text-only (today) | low | lightest | ✅ | n/a | keep as fallback |

### Troubleshooting depth

| Option | Pros | Cons |
|---|---|---|
| **Self-diagnosing branches (recommend)** | turns "broken" into a specific fix | a little logic |
| Static FAQ list | simple | user must self-match symptoms |
| Contact-only | easy | high support load, slow |

## Recommendation

**Invest in visual, captioned setup + an in-app self-diagnosing troubleshooter,
paired with 0013's single multi-app automation. Treat iCloud one-click install as
*not the answer* (offer a prebuilt shortcut only as a clearly-labeled minor
convenience). Make our own device-captured screenshots, with text captions and a
text fallback, reused across app, onboarding, and site.**

1. **Visual `SetupGuide`:** a screenshot + caption carousel of the real Shortcuts
   automation flow (New Automation → App → select apps → Is Opened → Run
   Immediately → add "Reflect Before Opening" → Ask Before Running off). Captioned,
   with a "show text steps" toggle for accessibility. Reuse in onboarding (0011)
   and on the site (0010).
2. **`Troubleshooter`:** symptom-first, but **self-diagnose** where possible:
   - run **`hasFired`** → *never fired* path (automation missing/wrong/disabled, or
     "Ask Before Running" on) vs *has fired* path.
   - run **`canOpenURL(scheme)`** → flag deep-link-back issues ("can't reopen this
     app — check the URL scheme").
   - branch on the user's answer to "what happens when you open the app?" (nothing
     / a banner first / pops up but won't return / it loops).
   - offer **"Test it now"** (reuse 0011's live test) and **"Re-watch setup."**
3. **Escape hatch:** "Still stuck?" → open a prefilled **GitHub issue** with
   **copyable, PII-free diagnostics** (iOS version, hasFired, scheme valid?,
   number of targets) — never auto-send.
4. **iCloud share:** document the limitation in-app ("Apple doesn't let apps create
   the automation for you"); *optionally* provide a prebuilt shortcut import link to
   skip the "add action" step, only if user-testing shows it helps.
5. **Assets:** capture on a **real device**; version them; note a recapture cadence
   for iOS UI changes.

### Troubleshooting flow (self-diagnosis first)

```mermaid
flowchart TD
    Start["“It's not working”"] --> Fired{hasFired ever?}
    Fired -->|No| AutoQ["When you open the app, what happens?"]
    AutoQ -->|Nothing| FixA["Automation missing/disabled or wrong app → re-watch setup, check it's enabled"]
    AutoQ -->|A banner/ask appears| FixB["“Ask Before Running” is ON → turn it OFF"]
    Fired -->|Yes| Scheme{canOpenURL(target)?}
    Scheme -->|No| FixC["Can't reopen the app → fix/replace the URL scheme"]
    Scheme -->|Yes| Loop{Does it loop?}
    Loop -->|Yes| FixD["Re-trigger loop → enable cooldown (0013)"]
    Loop -->|No| Test["“Test it now” (live test) → still broken? open a GitHub issue w/ diagnostics"]
    style FixA fill:#fff3cd,stroke:#f9a825
    style FixB fill:#fff3cd,stroke:#f9a825
    style FixC fill:#fff3cd,stroke:#f9a825
    style FixD fill:#fff3cd,stroke:#f9a825
```

### Self-diagnosis inputs

```mermaid
sequenceDiagram
    participant U as User ("help!")
    participant T as Troubleshooter
    participant V as AutomationVerification
    participant OS as canOpenURL

    U->>T: open troubleshooting
    T->>V: hasFired(target)?
    T->>OS: canOpenURL(target.urlScheme)?
    alt never fired
        T->>U: automation-side fixes (+ re-watch visual setup)
    else fired but scheme bad
        T->>U: URL-scheme fix
    else looks fine
        T->>U: "Test it now" → escalate to GitHub issue w/ diagnostics if needed
    end
```

## Example Code

> Illustrative; not compile-checked.

**Self-diagnosis primitives (the app already has both signals):**

```swift
import UIKit

struct SetupDiagnosis {
    let everFired: Bool
    let canReopen: Bool
    let iosVersion: String

    @MainActor
    static func run(for target: Target) -> SetupDiagnosis {
        SetupDiagnosis(
            everFired: AutomationVerification.hasFired(targetId: target.id),
            canReopen: URL(string: target.urlScheme).map(UIApplication.shared.canOpenURL) ?? false,
            iosVersion: UIDevice.current.systemVersion
        )
    }

    var likelyCause: String {
        if !everFired { return "The automation hasn't run yet — it may be missing, disabled, set to the wrong app, or “Ask Before Running” is still on." }
        if !canReopen { return "We can't reopen \(/* target */ "this app") — its URL scheme looks wrong, so “Open” can't send you back." }
        return "Setup looks correct. Let's test it live."
    }

    /// Copyable, PII-free report for a GitHub issue.
    var report: String {
        "AttentionMirror diagnostics — iOS \(iosVersion); everFired=\(everFired); canReopen=\(canReopen)"
    }
}
```

**A visual setup step (screenshot + caption + text fallback):**

```swift
struct SetupShot: View {
    let image: String       // asset in Resources/SetupShots
    let caption: String
    @State private var showText = false
    var body: some View {
        VStack(spacing: 10) {
            Image(image).resizable().scaledToFit()
                .accessibilityLabel(caption)            // a11y: caption IS the alt text
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(caption).font(.callout).multilineTextAlignment(.center)
        }
    }
}
```

**Optional prebuilt-shortcut import (with honest expectations):**

```swift
// Imports a SHORTCUT (the action), not the automation. The user still creates the
// "when app opens" trigger themselves — be explicit about that in the UI.
func importPrebuiltShortcut() {
    let url = URL(string: "shortcuts://import-shortcut?url=\(hostedShortcutURL)&name=Reflect%20Before%20Opening")!
    openURL(url)
}
```

## Risks And Open Questions

- **iCloud-share false hope (top risk).** Promising "one-click setup" then still
  requiring the manual automation would frustrate users. **Mitigation:** don't lead
  with it; if offered, label it precisely ("installs the action; you still create
  the automation — Apple's rule").
- **Using others' screenshots = copyright/quality/staleness.** **Mitigation:**
  capture our own on a device; version them; recapture when the Shortcuts UI
  changes.
- **Screenshot-only excludes some users.** **Mitigation:** every shot has a caption
  + a "show text steps" fallback; VoiceOver labels.
- **Diagnostics privacy.** A bug report must not leak PII (app names the user
  tracks, etc.). **Mitigation:** report only version + booleans + counts; user
  copies it manually; never auto-send.
- **`canOpenURL` needs the scheme declared** in `LSApplicationQueriesSchemes`, else
  it returns false even when valid. **Mitigation:** keep the registry's schemes
  declared; for custom user schemes, treat "false" as "couldn't verify," not
  "definitely broken."
- **Simulator can't reproduce the automation** for capture/QA. **Mitigation:**
  device captures; the troubleshooter's live test is device-only too.
- **Open question — static stills vs. a GIF/screen-recording?** Start with captioned
  stills (durable, accessible); add a short muted GIF if testing shows people want
  motion. (Same open question as 0010/0011.)
- **Open question — host a prebuilt shortcut at all?** Only if user-testing shows
  the "add action" step is a real stumbling block; otherwise skip the upkeep.

## Implementation Checklist

> **Implemented (logic + scaffold).** `BUILD SUCCEEDED` (iOS Simulator). The
> troubleshooter, self-diagnosis, visual setup-guide scaffold, GitHub escape
> hatch, and the honest iCloud note are all built and wired into the setup screen.
> The actual device-captured screenshots remain a content task (the scaffold
> renders captions now and drops images in when present).

- [ ] Capture our own **annotated screenshots** of the Shortcuts automation flow on
      a device → `Resources/SetupShots/`; write a caption per shot. *(Pending —
      device content task; `SetupStepCard` already renders them when present.)*
- [x] Build `SetupGuide` (caption + optional-screenshot cards) with captions as the
      always-present accessible fallback; wired into `SetupAutomationView`.
      *(Onboarding/site reuse still to do.)*
- [x] Build `Diagnostics` (`hasFired`, `canOpenURL`, iOS version) → cause string +
      copyable PII-free report.
- [x] Build the `Troubleshooter` flow (self-diagnose → symptom branches → fixes),
      with **"Test it now"** (preview) and **"Re-watch setup."**
- [x] Add a **"Still stuck?"** escape hatch that opens a prefilled GitHub issue with
      the diagnostics report (manual, no auto-send).
- [x] Add an in-app note (`OneTapSetupNote`) explaining **why one-click iCloud setup
      isn't possible**. *(Prebuilt-shortcut import link intentionally omitted — no
      hosted shortcut, and it wouldn't remove the manual automation anyway.)*
- [ ] Version the screenshot assets; note a recapture cadence. *(Pending the
      assets above.)*

## Validation Checklist

- [x] Setup shows **captioned step cards** with captions always present (text
      fallback by default) and `accessibilityLabel`s on images; renders correctly
      with no image assets yet.
- [x] The troubleshooter runs `SetupDiagnosis` on appear (`hasFired` +
      `canOpenURL`) and routes to a cause + symptom-specific fix. *(On-device
      "never fired" / "bad scheme" assertions pending hardware; Simulator runs the
      logic.)*
- [x] "Test it now" triggers the preview reflection.
- [x] The diagnostics report contains **only** iOS version + booleans + app count
      (no app names / PII) and opens a prefilled GitHub issue (manual send).
- [x] The iCloud note is labeled accurately (automations can't be shared) — no
      false "one-click setup" claim; no prebuilt-shortcut affordance ships.
- [ ] Screenshots match the current iOS Shortcuts UI (recapture check). *(Pending
      the screenshot assets.)*

## References

- [Apple — Shortcuts User Guide](https://support.apple.com/guide/shortcuts/welcome/ios)
- Internal: [0001 — Interception & setup friction](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0009 — MVP build spec (SetupAutomationView)](0009_%5Bx%5D_MVP_BUILD_SPEC.md) ·
  [0011 — Onboarding (live test)](0011_%5Bx%5D_ONBOARDING_FLOW.md) ·
  [0013 — Single multi-app automation](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md) ·
  built code: [`AutomationVerification`](../../AttentionMirror/Core/AutomationVerification.swift) ·
  [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift) ·
  [`SetupAutomationView`](../../AttentionMirror/Targets/SetupAutomationView.swift)
```

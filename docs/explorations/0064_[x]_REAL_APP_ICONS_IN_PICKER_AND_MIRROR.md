# Real App Icons In The Picker And Mirror

## Problem Statement

The picker rows (`TrackedAppsView`, onboarding's `PickAppStep`) show SF
Symbols, and the home rows show letter monograms on sand chips. Could we show
the *actual* app icons instead — Instagram's camera gradient, YouTube's red
play button? Icon sets are easy to find and easy to host, so the question is
twofold:

1. **Is it allowed?** Instinct says maybe not.
2. **Does it make sense memory/bundle-wise**, given the images would ship in
   the bundle (or be fetched at runtime)?

## Executive Summary

**The memory question is a non-issue; the rights question is the blocker.**

- Shipping icons for the entire 31-app catalog at chip resolution is roughly
  **1–2 MB of bundle and negligible runtime memory**. If this were purely a
  technical question, the answer would be "yes, trivially."
- But every real app icon is a **copyrighted work and a trademark of its
  developer**. App Review Guideline 5.2.1 says don't use protected third-party
  material without permission, and Apple's reviewers do not adjudicate fair
  use — they ask for written authorization. Bundling scraped icons (or worse,
  hosting a mirror of them ourselves) is redistribution of 31 companies'
  artwork without a license. The community icon packs one finds online
  (macosicons.com etc.) are fan-made *recreations*; their GPL license covers
  the site's code, not the underlying trademarks.
- The one Apple-sanctioned way to render real icons on iOS is
  `Label(ApplicationToken)` from **FamilyControls** — the OS draws the icon
  and the app never touches the artwork. We rejected FamilyControls for
  interception in 0032 for good reasons, and adopting it *only* for
  iconography would cost an entitlement request, an authorization prompt, and
  a second opaque identity alongside `urlScheme` that cannot be mapped back to
  our catalog. Not worth it for pictures.
- Runtime fetching (iTunes Search API `artworkUrl`) avoids the bundle but is
  licensed only "to promote store content" near a store badge — which a
  mirror-your-attention picker is not — and it leaks the user's tracked-app
  choices onto the network, which cuts against the app's everything-on-device
  stance.

**Recommendation: keep the 0060 monogram chips (they are three weeks old and
deliberate), and if more per-app visual identity is wanted, add a
deterministic per-app tint to the chip — color, not artwork.** Real icons
come for free on macOS already (`NSWorkspace`, icons read from the user's own
disk — the legitimate pattern), and would come for free on iOS the day we
adopt FamilyControls *for interception reasons*, if that day ever arrives.

## Current State In The Repository

### How an app is identified

- `AttentionMirror/Model/Target.swift` — the identity on iOS is the **URL
  scheme** (`urlScheme`, e.g. `"instagram://"`); `bundleIdentifier` is
  populated only on macOS and is `nil` for every iOS target. There is no
  `ApplicationToken` or anything FamilyControls-shaped anywhere in the model.
- `AttentionMirror/Core/SchemeRegistry.swift:41-81` — the catalog:
  31 `Entry(name:scheme:symbol:category:)` rows. Since 0059 this list is the
  **ceiling**: the custom-app form was deleted, so the icon set would be a
  closed, code-change-gated collection. (That is what makes bundling even
  *conceivable* — the set is finite and known at build time.)

### What each surface shows today

| Surface | File | Visual |
|---|---|---|
| Tracked-apps picker | `AttentionMirror/Targets/TrackedAppsView.swift:27-35` | `Image(systemName: row.symbol)`, 28 pt |
| Onboarding picker | `AttentionMirror/Onboarding/OnboardingFlow.swift:181` | `Label(entry.name, systemImage: entry.symbol)` |
| "Which app?" ask | `AttentionMirror/Reflection/ReflectionContainer.swift:110` | `Label(app.displayName, systemImage: app.sfSymbol)` |
| Home rows | `AttentionMirror/DesignSystem/AppRow.swift:12-20` | First-letter monogram on a 44×44 sand chip |
| Per-app mirror | `AttentionMirror/Mirror/MirrorView.swift` | **No icon at all** — identity is prose and the nav title |
| Weekly review cards | `AttentionMirror/Wrapped/WrappedCardFace.swift:112-113` | Name→symbol lookup back through the catalog |
| macOS picker | `AttentionMirrorMac/MacAppPicker.swift:42-55,75` | **Real icons**, `NSWorkspace.shared.icon(forFile:)` |

Two things worth underlining:

1. **The monogram chip is not a placeholder.** 0060 explicitly replaced the
   SF-symbol row treatment with "letter avatars on sand chips"
   (`0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md:221,232`), and
   `HomeScroll.Row` deliberately does not even pass `sfSymbol` through
   (`TargetsListView.swift:250-254`). An icons change is arguing *against* a
   three-week-old design decision, not filling a gap.
2. **macOS already has the honest version.** `NSWorkspace.shared.icon(forFile:)`
   renders icons that live on the user's own disk, locally, with nothing
   redistributed. iOS has no public equivalent — that asymmetry is by Apple's
   design, and it is the whole reason this question is hard.

### Infrastructure that does not exist

- `Assets.xcassets` contains only the app's own icon — no per-app images, no
  color sets. Adding ~31 icons would be the first real asset payload.
- No brand-color mapping of any kind; no favicon fetching for `WebTarget`
  rows either (`TrackedSitesView.swift:60-86` uses `globe`/`doc.text`).
- Zero occurrences of `FamilyControls`, `ApplicationToken`, or
  `FamilyActivityPicker` in any Swift file; the entitlements file has only
  the app group. README:145-150 and 0032 record the deliberate decision to
  intercept via Shortcuts automations + Safari extension instead.

## External Research

### The rights picture

- **App Review Guideline 5.2.1 (Intellectual Property):** "Don't use
  protected third-party material such as trademarks, copyrighted works, or
  patented ideas in your app without permission." Apps must be submitted by
  an entity that owns or has licensed the relevant rights.
- **Guideline 4.1(c), added November 2025:** "You cannot use another
  developer's icon, brand, or product name in your app's icon or name,
  without approval." Strictly this targets an app's *own* branding (the
  copycat crackdown), but it signals the direction of travel: Apple is
  tightening, not loosening, around third-party app identity.
- **Fair use does not clear review.** Reviewers do not adjudicate fair use;
  when 5.2 is triggered they request written authorization from the rights
  holder. Precedent runs from the 2009 iPhone-likeness rejections through the
  2014 Launcher takedown to present-day 5.2.2 rejections.
- **iTunes Search API terms:** `artworkUrl60/100/512` exist precisely so
  affiliates can show app icons, but the license limits promotional content
  to "promote store content," proximate to a store badge. A picker whose
  purpose is "which apps should I interrupt myself about" is not store
  promotion. Many utility apps do use these URLs and survive review — but
  that is per-reviewer lottery, not permission.
- **Hosted icon packs** (macosicons.com and similar, 30k+ icons, GPL): the
  open-source license attaches to the site and the submissions, not to the
  trademarks the icons depict — most are fan recreations of branded marks.
  Rehosting or bundling them inherits all of the original exposure plus a
  quality problem (they are stylized redraws, not the real icons).
- **The sanctioned iOS route:** FamilyControls' `Label(ApplicationToken)`.
  The token is opaque; the *system* renders the icon and name; the app never
  possesses the artwork and cannot even read the bundle id. This is legally
  clean because no third-party material ever enters our bundle or our hands.

### Why "just host them myself" is the worst variant

Bundling scraped icons is unlicensed *reproduction and distribution*.
Hosting them on our own server and fetching at runtime is that **plus**
operating an unlicensed distribution service, **plus** a per-user network
signal: the device asking our CDN for `instagram.png` and `grindr.png` tells
any network observer (and our server logs) exactly which apps this user is
trying to use less. For an app whose privacy story is "everything on device,
web reaches never enter the corpus," that is a self-inflicted wound
independent of the copyright question.

## Key Findings

1. **"Not allowed" is the right instinct.** Not because of a single bright-line
   rule against showing icons, but because every path to the real artwork
   (bundle it, host it, hotlink it) requires a license we don't have from 31
   separate rights holders, and Apple's review process resolves doubt by
   asking for authorization we can't produce.
2. **The memory concern is the one part that's fine.** 31 icons at 180×180
   PNG ≈ 20–50 KB each ≈ **1–2 MB bundle**, and at 44 pt display size the
   decoded images are a rounding error next to the Swift Charts views the
   mirror already renders. If a licensed path ever opens up, size will not be
   the objection.
3. **The only free-and-legal real icons are the ones the OS draws**: macOS
   today (`NSWorkspace`), iOS only via FamilyControls — which we rejected for
   deeper reasons than iconography (0032: shield can't render charts or free
   text; tokens can't map to URL schemes; picker can't be pre-seeded from our
   catalog).
4. **The design system already answered this question differently.** 0060
   chose monograms over symbols on purpose. The productive version of "more
   visual identity" is *within* that system (tinting the chip), not replacing
   it with third-party artwork.

## Options And Tradeoffs

```mermaid
flowchart TD
    Q[Want real app icons on iOS] --> A{Where does the artwork come from?}
    A -->|Bundle scraped icons| B[Unlicensed reproduction<br/>5.2.1 exposure<br/>~1-2 MB, technically trivial]
    A -->|Host + fetch at runtime| C[Unlicensed distribution<br/>+ leaks tracked-app choices to network<br/>+ offline misses]
    A -->|iTunes Search API| D[Licensed only to promote<br/>store content near a badge<br/>review lottery + network leak]
    A -->|"Label(ApplicationToken)"| E[Legally clean, OS renders it<br/>but requires FamilyControls entitlement,<br/>auth prompt, opaque parallel identity]
    A -->|Don't use real artwork| F[Monogram chips per 0060<br/>+ optional per-app tint]
    B --> X[Rejected]
    C --> X
    D --> Y[Not for our use case]
    E --> Z[Only if FamilyControls is ever<br/>adopted for interception itself]
    F --> R[Recommended]
```

| Option | Legal exposure | Privacy | Bundle/memory | Fit with codebase |
|---|---|---|---|---|
| A. Bundle real icons | High (5.2.1; 31 unlicensed works) | Fine (offline) | ~1–2 MB, fine | Easy (`SchemeRegistry` gains an asset name) |
| B. Self-host + fetch | Highest (distribution) | Bad (target list on the wire) | Zero bundle, cache on disk | Adds networking to an offline app |
| C. iTunes Search API | Medium (terms limit to store promotion) | Bad (same leak) | Zero bundle | Adds networking + lookup by name |
| D. FamilyControls `Label(token)` | None | Good | Zero | Poor: entitlement, auth UX, second identity, contradicts 0032 |
| E. Status quo monograms | None | Good | Zero | Already shipped (0060) |
| F. Monogram + per-app tint | Low (flat colors, no marks) | Good | Zero | One field on `SchemeRegistry.Entry`, `AppRow` tweak |

On option F's legal note: a single flat accent color keyed to an app name
("Instagram gets a warm magenta") is not the same as reproducing a logo or
trade dress; risk is low but not zero if we chase exact brand palettes.
Choosing colors from *our own* design palette, merely assigned per app, is
the safe framing — the goal is scannability (rows differ at a glance), not
brand mimicry.

## Recommendation

1. **Do not bundle, host, or hotlink real app icons.** Answer to the original
   question: the hosting/bundling paths are the "not allowed" ones; memory
   was never the problem.
2. **Keep the 0060 monogram chips** as the identity system on iOS.
3. **If rows need more differentiation, add a deterministic per-app tint**
   drawn from the design-system palette: a `tint` on `SchemeRegistry.Entry`
   (or a hash of the scheme into a fixed palette so no per-app data is
   needed), applied to the chip fill in `AppRow` and to the picker symbols.
   This is a small, safe, on-brand change — and it also covers `WebTarget`
   rows, which real icons never would.
4. **Revisit real icons only if FamilyControls is ever adopted for
   interception** (0032's decision would have to fall first). At that point
   `Label(token)` gives real icons for free and legally, and this doc's
   options table collapses to one row.

## Decision (2026-08-06)

**Documented, no action.** Ananta accepted the recommendation: no real
third-party icons; the 0060 monogram chips stay, and the optional tint idea
was not pursued. Two refinements from the follow-up discussion are recorded
here so any future revisit starts from the right place:

- **If real icons are ever wanted without FamilyControls**, the pragmatic
  route is the runtime iTunes Search API lookup (option C) — and its privacy
  objection has a clean mitigation this doc originally missed: fetch icons
  for the *entire catalog* once, identically for every user, never per
  selection. The network traffic then reveals nothing about any individual's
  choices, and everything after first launch is served offline from the
  local cache. Residual costs: bundle ids added to `SchemeRegistry` (it
  currently carries only URL schemes), and modest, recoverable review risk —
  the API's terms frame artwork as store promotion, but enforcement is loose
  and the realistic worst case is a reviewer asks for removal in an update.
- **The category-standard way to real icons** (what Opal, ScreenZen, and
  Clearspace do) remains adopting the Screen Time stack for interception
  itself, at which point `Label(token)` renders them system-side for free.

**Post-merge note (2026-08-06):** this doc was written against the 31-app
catalog; concurrently, `0061_[x]_RAISING_THE_CATALOG_CEILING.md` grew
`SchemeRegistry.known` to ~145 entries. The analysis scales linearly and the
conclusion is unchanged: bundling real icons would now be ~3–7 MB (still not
the blocker — rights are), and the catalog-wide fetch mitigation still holds
(more requests, still identical for every user). Read "31" as "the whole
catalog" throughout.

## Example Code

The tint variant, to show how small the recommended change is:

```swift
// SchemeRegistry.swift — no new data required: derive a stable palette index
extension SchemeRegistry.Entry {
    /// Stable per-app hue from the design palette. Never brand colors —
    /// the palette is ours; the assignment is just a stable hash.
    var chipTint: Color {
        let palette: [Color] = [Tokens.chipClay, Tokens.chipMoss,
                                Tokens.chipSlate, Tokens.chipDusk]
        var hasher = Hasher()          // NB: use a stable hash (e.g. FNV-1a
        hasher.combine(scheme)         // over scheme's UTF-8), not Hasher,
        let h = hasher.finalize()      // which is seeded per-launch
        return palette[abs(h) % palette.count]
    }
}

// AppRow.swift — the only rendering change
.background(
    RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(tint ?? Tokens.chip)
)
```

(The caveat in the comment is real: `Hasher` is randomly seeded per process,
so an implementation would use a deterministic hash of the scheme string.)

## Risks And Open Questions

- **Does the tint fight the sand-and-ink calm of 0060?** Four muted palette
  colors probably don't, but this is a design call — worth a one-screen
  mockup before committing, and it touches the tight-tolerance pixel goldens
  (`AttentionMirrorTests/ComponentSnapshots/card-app-rows*.png`,
  `home-*.png`; recording steps in `ComponentSnapshotTests.swift:12-22`).
- **Do we ever want favicons for web targets?** Fetching
  `apple-touch-icon`/favicons for user-added sites is more defensible
  (nominative use, and the user already visits the site) but reintroduces the
  network-leak problem for sensitive hosts. Out of scope here; flag for a
  future exploration if site rows ever feel too anonymous.
- **Could per-app *original* glyphs (commissioned artwork evoking each app)
  thread the needle?** Stylized lookalikes are still derivative of the marks
  they evoke (that is exactly what 4.1(c) polices for app icons). Not
  recommended.
- **31 today, more tomorrow:** the catalog is closed but growable; any
  per-app visual data added to `SchemeRegistry.Entry` becomes part of the
  cost of adding an app. The hash-derived tint avoids even that.

## Implementation Checklist

The recommended path was a decision plus one optional change:

- [x] Accept the decision: no real third-party icons on iOS; monograms stay
      (Ananta, 2026-08-06).
- [x] Note that `Label(ApplicationToken)` remains the only sanctioned
      real-icon route, contingent on ever adopting FamilyControls (recorded
      in the Decision section above).
- Not pursued: the optional per-app tint mock-up and its follow-on items
  (palette mapping in `AppRow`/pickers, snapshot re-recording). Revisit
  within 0060's design system if rows ever feel too uniform.

## Validation Checklist

Trivially satisfied by the no-action outcome:

- [x] Nothing ships that depicts third-party marks; no new 5.2.x exposure.
- [x] Bundle size delta from this exploration is zero (no image assets).
- [x] No new network requests at runtime; the offline posture is unchanged.
- The tint validation items (glanceability, goldens, on-device check) fall
  away with the tint.

## References

- `docs/explorations/0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md` — why
  FamilyControls was rejected; token/`Label(token)` constraints (lines 133–148, 459)
- `docs/explorations/0059_[_]_CATALOG_ONLY_APP_TRACKING.md` — the closed catalog
- `docs/explorations/0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md` —
  the monogram-chip decision this doc upholds
- `docs/explorations/0034_[x]_MACOS_APP_AND_DESKTOP_BROWSER_INTERCEPTION.md` —
  the NSWorkspace real-icon route on macOS
- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) — 5.2.1, 5.2.2, 4.1(c)
- [Apple: Copyright and Trademark Guidelines for third parties](https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html)
- [9to5Mac on the Nov 2025 copycat guideline 4.1(c)](https://9to5mac.com/2025/11/13/apple-tightens-app-review-guidelines-to-crack-down-on-copycat-apps/)
- [iTunes Search API overview](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/index.html) and [Performance Partners terms context](https://performance-partners.apple.com/search-api)
- [TechCrunch: Apple rejects Launcher (2014)](https://techcrunch.com/2014/09/29/apple-rejects-launcher-the-app-that-lets-you-launch-other-apps-from-ios-8-notification-center/)
- [PTKD Journal: fair use does not clear 5.2.2](https://ptkd.com/journal/app-store-rejection-5-2-2-third-party-ip-ai-icons)
- [macosicons.com](https://macosicons.com/) — example of the hosted icon lists in question (community recreations, GPL site license ≠ trademark license)

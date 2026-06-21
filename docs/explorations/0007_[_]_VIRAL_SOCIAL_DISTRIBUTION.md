# Attention Mirror — Viral Social Distribution

> **Status:** Exploration. How the app spreads: shareable stats, an "Apps in
> Review" (Spotify‑Wrapped‑style) recap, playful archetypes, and optional
> anonymous aggregation. Pairs with
> [0006 — Monetization & Pay Gating](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md)
> (share = free funnel top; Pro = depth) and is tightly constrained by the
> **local‑first, on‑device, sensitive‑data** promises of
> [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)–[0005](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md),
> especially the NSFW handling in [0002](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md).

> **Implemented (partial, this pass):** the on-device archetype engine, the **Apps-in-Review swipeable carousel** (archetype + per-app cards, `ImageRenderer`), and sensitive hard-exclusion. Deferred: anonymous aggregation (DP/CloudKit), the App Clip, and video clips.

## Problem Statement

We want a **viral distribution loop**: something users *want* to share that pulls
new people in. Ideas:

- A **shareable recap of your stats** — a little GIF/animation of clicking
  through your panels ("this is why I normally open this app"); an **"Apps in
  Review"** à la Spotify Wrapped touring your top apps and why you open them.
- **Playful archetypes** — "you're an Insomniac / a Doomscroller / a Researcher"
  — an identity label you'd share, never a judgment.
- **Anonymous aggregation** — "here are the most common reasons people open
  Instagram," and where *you* fit.

The hard constraint: this app's whole foundation is **private, on‑device, and
often deeply sensitive** (it literally tracks porn/NSFW reasons in 0002). So the
question isn't just "what's shareable?" — it's **"how do we build a viral loop
without betraying the privacy that makes the product trustworthy?"**

## Executive Summary

- **Spotify Wrapped works because it's *identity expression*, not brand
  promotion.** Users share Wrapped to say something about *themselves*; the brand
  rides along. It combines **self‑discovery** + **socially‑acceptable identity
  sharing** in **pre‑designed vertical story cards**, framing the user as the
  "main character." In 2023 it drove **2B+ social impressions**
  ([Why Wrapped is genius](https://medium.com/@chris.essey/why-spotify-wrapped-is-a-genius-marketing-campaign-a2cd10c70d09),
  [NoGood: Wrapped strategy](https://nogood.io/blog/spotify-wrapped-marketing-strategy/)).
  Our archetypes + git‑open‑log (0005) are a ready‑made version of this.
- **We already have the assets.** The **git‑open‑log heatmap** and **reason
  sparklines** (0005) are share‑ready visuals; the canonical reasons (0003) make
  **archetypes** computable; the data is rich and personal.
- **Everything personal renders *on‑device*.** `ImageRenderer` (iOS 16+) turns
  any SwiftUI view into a shareable image; `ReplayKit`/frame capture makes the
  "click‑through" GIF/video — **no server, nothing uploaded**
  ([ImageRenderer](https://swiftwithmajid.com/2023/04/18/imagerenderer-in-swiftui/),
  [ReplayKit clips](https://developer.apple.com/documentation/replaykit)). The
  archetype is computed locally. The viral artifact never requires the cloud.
- **Privacy is the design center, not a disclaimer.** Sharing is **opt‑in and
  user‑curated**, and **sensitive categories (NSFW from 0002, anything marked
  sensitive) are hard‑excluded by default** — never offered for sharing, never
  aggregated. Nothing auto‑posts.
- **Anonymous aggregation is the *only* part that needs a backend** — and it's the
  riskiest. If we do it: **strictly opt‑in, aggregate‑only, with k‑anonymity +
  differential privacy**, no raw events, no sensitive categories. **Recommend
  deferring it to v2** and shipping the on‑device viral loop first; the personal
  share + archetype already drive virality without any data leaving the phone.
- **Make the share free, gate the depth (0006).** The shareable recap/archetype is
  the **top of the funnel** — free for everyone (Wrapped is free). **Pro** is the
  *ongoing* mirror. Embed a soft install hook (App Clip / smart link) in shared
  artifacts to close the loop.

## Current State In The Repository

Still pre‑code; this builds on:

- **0005's visuals** — the git‑open‑log heatmap and sparklines are the share
  cards' raw material; the neutral, identity‑forward aesthetic is exactly
  Wrapped‑appropriate.
- **0003's canonical reasons** — archetypes are derived by clustering a user's
  canonical‑tag distribution on‑device.
- **0002's `isSensitive` / privacy modes** — the hard gate for what can *ever* be
  shared or aggregated. NSFW is never in scope.
- **0001/README local‑first** — the personal viral loop must preserve "no account,
  no backend in v1"; aggregation is the one feature that would break it, hence
  deferred/opt‑in.

Proposed additions:

```
AttentionMirror/
  Share/
    Recap/          # "Apps in Review" swipeable story cards (ImageRenderer)
    Archetype/      # on-device archetype computation + card
    Clip/           # GIF/video of the click-through (ReplayKit / frame capture)
    Curate/         # opt-in selection; default-exclude sensitive (0002)
  Aggregation/      # (v2, opt-in) k-anon + DP client; CloudKit/minimal endpoint
```

## External Research

### Why Spotify Wrapped goes viral

- **Identity, not advertising.** "Users spread Wrapped because it represents their
  identity, not because Spotify tells them to." Sharing your Wrapped is sharing
  *you* ([Wrapped is genius](https://medium.com/@chris.essey/why-spotify-wrapped-is-a-genius-marketing-campaign-a2cd10c70d09)).
- **Self‑discovery.** Learning something about yourself ("I listened to them *that*
  much?") is intrinsically motivating to share ([Binghamton: why Wrapped goes
  viral](https://www.binghamton.edu/news/story/5948/why-spotify-wrapped-goes-viral-every-year-binghamton-university-experts-weigh-in)).
- **Designed for the feed.** Pre‑designed **vertical, swipeable** cards in
  Instagram‑Stories format; native to every platform.
- **Narrative.** Raw data → a story where the user is the **main character**.
- **FOMO + cadence.** A recurring moment everyone anticipates; non‑users are left
  out, which itself drives installs.

### Archetypes / personality labels as a viral primitive

- Personality‑type content (16Personalities, Spotify's "listening personality,"
  Receiptify‑style data artifacts) spreads because a **label that feels like you**
  is identity‑affirming and conversation‑starting. "Insomniac / Doomscroller /
  Researcher" is exactly this pattern — and our canonical reasons (0003) make it
  data‑driven rather than a quiz.

### On‑device generation (no server)

- **`ImageRenderer`** (iOS 16+) renders any SwiftUI view to an image at chosen
  scale/size — ideal for share cards ([ImageRenderer](https://swiftwithmajid.com/2023/04/18/imagerenderer-in-swiftui/),
  [exporting SwiftUI views](https://www.createwithswift.com/exporting-swiftui-views-to-images-with-imagerender/)).
- **`ReplayKit`** clip buffering / screen capture (or rendering frames to video
  with `AVFoundation`) produces the **GIF/video** of clicking through panels
  ([ReplayKit](https://developer.apple.com/documentation/replaykit)).
- **`ShareLink`** hands the artifact to the system share sheet. All of this runs
  **locally**; nothing is transmitted.

### Privacy‑preserving aggregation (if/when we do it)

- **k‑anonymity** ensures each contribution is indistinguishable among ≥ k others;
  **differential privacy** adds calibrated noise so no single user is identifiable
  ([Immuta: differential privacy](https://www.immuta.com/blog/differential-privacy-a-sound-way-to-protect-private-data/),
  [k‑anonymity](https://satoricyber.com/data-masking/how-k-anonymity-preserves-data-privacy/)).
  Apple itself uses on‑device DP for aggregate telemetry — the model to emulate:
  **only send privatized aggregates, never raw events, and never sensitive
  categories.**

## Key Findings

1. **Share the user, not the app.** The viral unit is the user's identity
   (archetype) and self‑discovery (their mirror), packaged as feed‑native cards.
   The app's growth is a side effect of people expressing themselves.
2. **We can be fully viral with zero data leaving the device.** Personal cards,
   archetypes, and click‑through clips are all generated locally. This is a
   *competitive advantage*: a privacy‑first Wrapped.
3. **Sensitive data is radioactive and must be hard‑gated.** NSFW (0002) and any
   `isSensitive` target are **never** shareable or aggregated — excluded by
   default, not by user diligence. One leak destroys trust.
4. **Aggregation is the only backend‑needing, privacy‑risky piece.** It's
   genuinely cool ("where do I fit?") but it's where promises break. Defer to v2;
   if built, k‑anon + DP, opt‑in, aggregate‑only, no sensitive categories.
5. **Free share, paid depth.** The recap/archetype is the acquisition engine and
   must be free (0006); Pro is the ongoing mirror. Embed an **App Clip / smart
   link** so a shared card can convert a viewer into a user in one tap.
6. **Cadence multiplies reach.** Beyond an annual "Apps in Review," periodic
   "mirror moments" (weekly/monthly mini‑recaps) create recurring shareable beats
   and reinforce the habit (ties to 0004's reactivity).

## Options And Tradeoffs

### The viral loop (on‑device first)

```mermaid
flowchart LR
    Use["User reflects / checks in (0001-0004)"] --> Gen["On-device: archetype + recap cards\n(ImageRenderer / ReplayKit)"]
    Gen --> Curate["Opt-in curate\n(sensitive HARD-excluded, 0002)"]
    Curate --> Share["Share to Stories / messages\n(ShareLink)"]
    Share --> See["Friend sees identity-framed card"]
    See --> Hook["App Clip / smart link"]
    Hook --> Install["Install -> first reflection"]
    Install --> Use
    style Gen fill:#d6f5d6,stroke:#2e7d32
    style Curate fill:#fff3cd,stroke:#f9a825
```

### What's shareable — and what's never

| Artifact | Source | Where generated | Shareable? |
|---|---|---|---|
| **Archetype card** ("Midnight Doomscroller") | canonical reasons (0003) | on‑device | ✅ free |
| **Apps in Review** (Wrapped‑style cards) | per‑app reasons + heatmap (0005) | on‑device | ✅ free, **non‑sensitive apps only** |
| **Click‑through clip** (GIF/video) | reflection panels | on‑device | ✅ opt‑in |
| **Where I fit vs. everyone** | aggregation (v2) | backend + DP | ⚠️ opt‑in, deferred |
| **NSFW / sensitive reasons (0002)** | — | — | ❌ **never** |

### Aggregation: build, defer, or skip

| Option | Pro | Con | Verdict |
|---|---|---|---|
| **Skip aggregation** | zero privacy risk; ship now | loses "where I fit" | acceptable v1 |
| **Defer to v2, opt‑in + DP (recommend)** | viral now, social proof later, done right | engineering + careful DP | **Recommend** |
| Aggregate eagerly | richest social proof | highest trust risk; one leak fatal | reject for now |

### Card generation tech

| Need | Tech | Notes |
|---|---|---|
| Static cards | `ImageRenderer` (iOS 16+) | render SwiftUI → image, tune scale |
| Click‑through clip | `ReplayKit` / `AVFoundation` frames | local video/GIF |
| Hand to socials | `ShareLink` / share sheet | native, per‑platform |
| Viewer → install | **App Clip** + smart/universal link | one‑tap try, closes loop |

## Recommendation

**Ship an on‑device, privacy‑first viral loop now — a playful archetype card and a
Spotify‑Wrapped‑style "Apps in Review," generated locally, opt‑in, with sensitive
content hard‑excluded — make it free, and embed an App Clip hook. Defer anonymous
aggregation to v2 and only build it with k‑anonymity + differential privacy.**

1. **Archetype engine (on‑device):** cluster the user's canonical‑reason
   distribution (0003) into playful, **non‑judgmental** archetypes (Midnight
   Doomscroller, The Researcher, The Boredom‑Filler, The Insomniac). Compute
   locally; let users pick which to share.
2. **"Apps in Review" recap:** swipeable, vertical, feed‑native story cards built
   from per‑app reasons + the git‑open‑log heatmap (0005), rendered with
   `ImageRenderer`. **Default to the most common, non‑sensitive apps**; sensitive
   targets (0002) never appear.
3. **Click‑through clip:** an optional satisfying GIF/video of the reflection
   panels via `ReplayKit`/frame capture.
4. **Curation + safety:** an explicit, preview‑before‑share flow; **sensitive
   hard‑excluded by default**; nothing auto‑posts; one‑tap "exclude this app."
5. **Free + funnel hook:** the recap/archetype is **free** (0006); each shared
   artifact carries an **App Clip / smart link** so a viewer can try their own
   archetype in one tap, then install.
6. **Cadence:** annual "Apps in Review" + opt‑in monthly "mirror moments" for
   recurring reach.
7. **Aggregation (v2, opt‑in):** if/when built — **k‑anonymity + differential
   privacy**, aggregate‑only, **no raw events, no sensitive categories**, on a
   minimal endpoint or CloudKit public aggregates (0003); clear consent.

### On‑device card generation (no server)

```mermaid
sequenceDiagram
    actor User
    participant App as Attention Mirror
    participant IR as ImageRenderer / ReplayKit
    participant Sheet as Share sheet (ShareLink)

    User->>App: "Share my Apps in Review"
    App->>App: compute archetype + recap from LOCAL data
    App->>App: filter out sensitive/NSFW (0002) by default
    App->>User: preview cards (curate / toggle apps)
    User->>App: confirm selection
    App->>IR: render SwiftUI cards -> image / clip (on device)
    IR-->>App: image / video
    App->>Sheet: ShareLink(image, smart-link + App Clip)
    Note over App,Sheet: nothing uploaded; artifact + install hook only
```

### Privacy gate (what can leave the phone)

```mermaid
flowchart TD
    D[(On-device data)] --> S{Category?}
    S -->|sensitive / NSFW 0002| Block[NEVER shared or aggregated]
    S -->|non-sensitive| Share{User action?}
    Share -->|opt-in share| Card[on-device card -> Stories]
    Share -->|opt-in aggregate v2| DP[k-anon + DP -> aggregate only]
    Share -->|default| Stay[stays on device]
    style Block fill:#ffd6d6,stroke:#c62828
    style DP fill:#fff3cd,stroke:#f9a825
    style Card fill:#d6f5d6,stroke:#2e7d32
```

## Example Code

> Illustrative, not compile‑checked.

**Render a share card from local data (no network):**

```swift
@MainActor
func makeArchetypeCard() -> UIImage? {
    let archetype = ArchetypeEngine.compute(from: LocalStore.canonicalDistribution()) // on-device
    let card = ArchetypeCard(archetype: archetype,                                     // SwiftUI view
                             heatmap: LocalStore.openLog(excludingSensitive: true))    // 0002 gate
    let renderer = ImageRenderer(content: card.frame(width: 1080, height: 1920))       // story size
    renderer.scale = UIScreen.main.scale
    return renderer.uiImage
}
```

**Hard‑exclude sensitive targets from anything shareable:**

```swift
extension LocalStore {
    static func shareableTargets() -> [Target] {
        all().filter { !$0.isSensitive }          // 0002: NSFW/sensitive never eligible
             .sorted { $0.openCount > $1.openCount }
    }
}
```

**Share with an install hook (App Clip / smart link):**

```swift
struct ShareRecapButton: View {
    let image: UIImage
    var body: some View {
        ShareLink(item: Image(uiImage: image), preview: .init("My Apps in Review", image: Image(uiImage: image))) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        // The card art embeds a subtle https://attentionmirror.app/clip smart link
        // -> App Clip: "see your own archetype" -> install.
    }
}
```

**Aggregation client (v2) — privatized, aggregate‑only, opt‑in:**

```swift
// Only ever sends DP-noised counts for NON-sensitive canonical reasons.
func contributeAggregate() async {
    guard Consent.aggregationOptIn, KAnonymity.cohortSizeOK else { return }
    let counts = LocalStore.canonicalCounts(excludingSensitive: true)      // 0002 gate
    let privatized = DifferentialPrivacy.randomizedResponse(counts, epsilon: 2.0)
    try? await AggregateEndpoint.submit(privatized)                        // no raw events ever
}
```

## Risks And Open Questions

- **Sensitive‑data leak (catastrophic).** Sharing/aggregating NSFW or sensitive
  reasons would destroy trust and could harm users. **Mitigation:** hard‑exclude
  by default at the data layer (`isSensitive`), preview‑before‑share, no
  auto‑post, never aggregate sensitive categories — belt *and* suspenders.
- **Re‑identification via aggregation.** Small cohorts + rich attributes can
  de‑anonymize. **Mitigation:** k‑anonymity threshold, differential privacy,
  aggregate‑only, defer until the user base is large enough for safe cohorts.
- **Judgment creep.** Archetypes could feel like labels‑as‑shame ("you're an
  addict"). **Mitigation:** playful, affirming, neutral framing (0002/0005 ethos);
  user can rename/hide; never clinical or moralizing.
- **Over‑sharing regret.** Users may share more than intended in the moment.
  **Mitigation:** explicit curation, clear preview, undo, conservative defaults.
- **Virality vs. the quiet‑tool brand.** A loud Wrapped could clash with a calm,
  private app. **Mitigation:** keep sharing opt‑in and tasteful; it's an offer,
  not a nag.
- **App Store / privacy compliance.** Aggregation needs clear consent (Guideline
  5.1) and an accurate privacy nutrition label. **Mitigation:** opt‑in consent
  copy; label reflects "data not collected" for v1 on‑device‑only.
- **Open question — cadence.** Annual only, or monthly "mirror moments"? Monthly
  sustains reach but risks fatigue; A/B it.
- **Open question — archetype taxonomy.** Fixed fun set vs. generated labels?
  Lean on a curated, human‑reviewed set to avoid weird/offensive outputs.
- **Open question — should aggregation ever ship?** It's optional; the on‑device
  loop may be enough. Decide based on demand + ability to do DP correctly.

## Implementation Checklist

- [ ] Build the **on‑device archetype engine** over canonical reasons (0003) with
      a curated, playful, non‑judgmental label set.
- [ ] Build **"Apps in Review"** swipeable story cards (`ImageRenderer`) from
      per‑app reasons + the git‑open‑log heatmap (0005).
- [ ] Build the optional **click‑through clip** (`ReplayKit`/`AVFoundation`).
- [ ] Implement the **curation flow**: preview, per‑app toggle, **sensitive
      hard‑excluded by default** (0002), no auto‑post.
- [ ] Add **`ShareLink`** export with an embedded **App Clip / smart link**.
- [ ] Build the **App Clip** ("see your own archetype") as the viewer→install hook.
- [ ] Keep all of the above **free** (0006); wire only *deeper* recaps to Pro.
- [ ] Add **cadence**: annual recap + opt‑in monthly "mirror moments."
- [ ] **(v2, opt‑in)** aggregation client with **k‑anonymity + differential
      privacy**, aggregate‑only, no sensitive categories, explicit consent.

## Validation Checklist

- [ ] A share card is generated **entirely on‑device** (verify with a proxy: no
      network calls during generation/share).
- [ ] **Sensitive/NSFW targets never appear** in any recap, archetype, or share
      preview — even if they're the user's most‑used (verify with a sensitive
      target present).
- [ ] Nothing is shared without explicit user action; the preview matches exactly
      what gets exported; per‑app exclusion works.
- [ ] A shared card opens an **App Clip / smart link** that lets a non‑user try
      their archetype and install in one tap.
- [ ] Archetype copy reads playful and non‑judgmental; users can rename/hide.
- [ ] The recap/archetype is **free** (no paywall blocks sharing); Pro adds depth
      without gating the viral artifact.
- [ ] **(v2)** aggregation only transmits DP‑privatized aggregates, only when
      opted in and cohort ≥ k; no raw events; consent + privacy label are accurate.

## References

- Spotify Wrapped virality:
  [Why Wrapped is genius](https://medium.com/@chris.essey/why-spotify-wrapped-is-a-genius-marketing-campaign-a2cd10c70d09) ·
  [NoGood: Wrapped strategy](https://nogood.io/blog/spotify-wrapped-marketing-strategy/) ·
  [Binghamton: why it goes viral](https://www.binghamton.edu/news/story/5948/why-spotify-wrapped-goes-viral-every-year-binghamton-university-experts-weigh-in)
- On‑device generation:
  [ImageRenderer in SwiftUI](https://swiftwithmajid.com/2023/04/18/imagerenderer-in-swiftui/) ·
  [Exporting SwiftUI views to images](https://www.createwithswift.com/exporting-swiftui-views-to-images-with-imagerender/) ·
  [ReplayKit](https://developer.apple.com/documentation/replaykit)
- Privacy‑preserving aggregation:
  [Differential privacy (Immuta)](https://www.immuta.com/blog/differential-privacy-a-sound-way-to-protect-private-data/) ·
  [k‑anonymity (Satori)](https://satoricyber.com/data-masking/how-k-anonymity-preserves-data-privacy/)
- Internal: [0002 — Sensitive content](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) ·
  [0003 — Canonical reasons](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0005 — Visual design](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) ·
  [0006 — Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md)
```

# Wrapped-Style Weekly Review Cards

## Problem Statement

The weekly review stack (0038–0042) produces a good five-field `WeeklyReview`, but
the only place it renders today is a DEBUG developer harness (`ModelLabView`). There
is no consumer surface, no scheduling, no persistence, and no sharing. Meanwhile the
review's whole personality — dry wit, mirror-not-coach, the user's own words quoted
back — is exactly the kind of content people screenshot and send to friends.

We want to redesign the weekly review experience as a Spotify-Wrapped-style flow:

1. **One hero card** — a screenshot-sized essay of the week. One screen of text, no
   scrolling, easy to capture.
2. **A swipeable carousel of 4–6 highlight cards** — one per app or theme: the app
   you reached for most, when you reach (time of day), the reason you gave most
   often, the funniest thing you said, the times you walked away.

Tone target: a mirror pointed back at yourself. Slightly embarrassing, never
shaming — embarrassing enough to be funny, not so embarrassing you wouldn't post it.

## Executive Summary

- **This is greenfield UI on a solid data contract.** `WeeklyDigest` +
  `WeeklyReview` already carry almost everything the cards need. The work is a card
  contract, a consumer view, share export, and the missing plumbing (storage,
  scheduling) that 0042/0038 already designed.
- **Keep the doctrine: Swift derives, the model phrases.** A deterministic
  `CardComposer` selects which cards a week has earned (evidence-gated, like 0037's
  insights) and hands the model a *card manifest*. The model fills copy slots — a
  title and a caption per card — inside a strict JSON schema (prompt v6). It never
  picks the cards and never computes a number.
- **The essay card is the `paragraph` arm, promoted.** 0040's A/B paragraph mode
  becomes the hero: a 90–120 word essay hard-capped to fit one 9:16 screen.
- **Shareability is a rendering problem, not a screenshot problem.** Each card gets
  a dedicated `ImageRenderer` export (1080×1920, branding footer, explicit
  environment injection) behind a `ShareLink`. On-screen cards are also
  screenshot-clean: branding and week label live *on* the card, controls live
  *outside* it.
- **The "personality label" trick ships as a closed enum.** Wrapped's most-shared
  card is the archetype card ("Midnight Scroller"). We get the fun without the risk
  by letting the model pick from ~12 fixed archetypes; Swift owns the art.
- **External research found no weekly-cadence Wrapped precedent** — every analog
  (Spotify, Duolingo, Strava, Gentler Streak) is annual. Weekly is white space,
  which cuts both ways: novelty, but untested fatigue. Mitigation: decks vary
  week-to-week by construction (card selection is data-gated), and the review is
  pull-plus-one-notification, never a nag.

## Current State In The Repository

What exists (all real paths):

- **Raw events** — `Attempt` (`AttentionMirror/Model/Attempt.swift:12-56`): target,
  freeform `reasonLabel`, `outcome` (`opened`/`attempted`/`paused`/`cooldown`),
  `startedAt`, `secondsToDecide`, `feeling`, `isCountedReach`. Conversation text in
  `ChatMessage`, keyed by attempt. Sensitive targets are excluded upstream.
- **The digest** — `WeeklyDigest` (`AttentionMirror/Review/WeeklyDigest.swift:12-48`):
  `apps: [AppWeek]` (per-app `reaches`, `opens`, pre-formatted `comparison`,
  `topReason`, `peakHour`), `hourHistogram[24]`, `findings` (0037, still empty),
  `reachLog` + `reflections` (0041), `firstWeek`, `lastHeadline`, and the lint's
  `allNumerals` set. Built by `RealWeekDigest.swift` (DEBUG-only today).
- **The review contract** — `WeeklyReview`
  (`AttentionMirror/Review/WeeklyReview.swift:7-26`): `headline`, `changed[≤3]`,
  `steady[≤3]`, `noticing`, optional `paragraph`. Strict JSON schema enforced in
  `OpenRouterClient.swift:199`.
- **Writers** — `ReviewWriter` protocol (`AttentionMirror/Review/ReviewWriter.swift:28`)
  with `TemplateWriter` (deterministic floor) and `OpenRouterWriter` (BYOK lab).
  Prompt v5 (`AttentionMirror/Review/Prompts/review-prompt-v5.txt`) is the freeform
  pivot: thematic aggregation is the model's job, quotes verbatim, dry wit, no em
  dashes / exclamation marks / emoji.
- **Lint** — `ReviewLint.swift`: bans em dashes and coach-voice phrases, caps words
  at 230, and flags any numeral not in `digest.allNumerals`. Failure demotes to
  `TemplateWriter`.
- **Proto-components worth lifting** — in `ModelLabView.swift`: `ReviewCardBody`
  (line 539), `WeekStrip` + `AppChip` (608/630), `Sparkline`,
  `emphasizingNumbers(_:)` (588).
- **Design system** — `Theme.swift` (SF Rounded, corner 14, `contentCard()`),
  `GlassControl.swift` with the hard rule *"data never renders directly on glass —
  glass wraps controls only."* Plus the accent-on-accent lesson
  (`ChatComposer.swift:114`): never accent-tinted labels on accent surfaces.

What does **not** exist: a consumer review view, review scheduling
(`CheckInScheduler.swift` is the pattern to copy), stored reviews (0042 is
design-only), and any `ImageRenderer`/share-card code. `AttentionMirrorShare/` is
the Safari capture extension (0033), unrelated.

```mermaid
flowchart LR
    A[Attempt + ChatMessage\nSwiftData] --> B[RealWeekDigest.build]
    B --> C[WeeklyDigest]
    C --> D[DigestDocument.render\n3-layer markdown]
    D --> E[ReviewWriter\nOpenRouter or Template]
    E --> F[WeeklyReview 5 fields]
    F --> G[ReviewLint]
    G -->|today| H[ModelLabView\nDEBUG only ⚠️]
    style H fill:#fdd,stroke:#c66
```

## External Research

- **Wrapped mechanics.** Design the shareable artifact first, then build the
  experience around it; cards are 9:16 story-sized and screenshot-ready in seconds.
  The "personality type" card is the engagement multiplier — a low-effort identity
  label people compare and meme. Data → identity: bold color and ownership cues make
  stats feel like self-branding material. (uxplaybook.org teardown; design-bootcamp
  and emotion-led-UX analyses on Medium.)
- **Why people share unflattering stats.** Wrapped's staying power is
  memeification — self-deprecating humor signals self-awareness, and reads better
  socially than boasting. Key design implication: **the data does the roasting, so
  the app stays neutral.** A card that states "You opened Instagram 34 times.
  Mostly at 11pm." is funnier and safer than copy that editorializes the judgment.
- **Prior art is all annual.** Duolingo Year in Review (single summary card, share
  incentives), Strava Year in Sport (in-app story, stat cards), Gentler Streak
  Activity Recap (narrative, deliberately non-competitive — the closest tonal
  analog), Letterboxd year stats. Opal has *weekly* focus reports but as an in-app
  dashboard, not a shareable artifact. **No confirmed weekly Wrapped-style deck
  exists in this space.**
- **SwiftUI share rendering.** `ImageRenderer` renders with an *empty* environment —
  color scheme, dynamic type, and locale must be injected explicitly or gradients
  and colors come out wrong; only pure SwiftUI renders (no representables); use
  `scale` = 3 and explicit `proposedSize`. Pair with `ShareLink` +
  `Transferable`/`ProxyRepresentation` and a `SharePreview`.
- **Instagram Stories direct hand-off** (`com.instagram.sharedSticker` pasteboard)
  is undocumented in Meta's current portal and unreliable in 2026 — the standard
  share sheet (where Instagram appears as a target) is the future-proof path.
  TikTok's Share Kit is maintained but lower priority.

## Key Findings

1. **The five review fields nearly are the deck.** `headline` → hero,
   `changed`/`steady` → highlight material, `noticing` → a natural closer card.
   The redesign is less "new pipeline" than "new contract shape + first real UI."
2. **Card selection must be deterministic and evidence-gated.** 0037's core lesson
   applies directly: a card is a claim, and claims need floors. A quote card
   requires a substantive reflection; a comparison card requires `!firstWeek`; a
   clock card requires a real peak (not a flat histogram). Swift decides; the model
   writes.
3. **The existing tone system is already the moat.** v5's mirror voice plus the
   lint's coach-phrase ban is precisely the "neutral app, roasting data" posture
   the research says makes stats shareable. Snark needs one new guardrail, not a
   new voice: punch at the behavior, never the person; the user must come off as
   *in on the joke*.
4. **One screen of essay is a hard layout budget.** At SF Rounded ~17pt on a 9:16
   card with title and footer, the essay budget is roughly 90–120 words — tighter
   than v5's 150–200. The word cap must move into the schema description *and* the
   lint, because "fits one screen" is the product promise.
5. **Shareability constraints reshape the visual system, deliberately.** Wrapped
   cards need bold, ownable backgrounds; the app is intentionally neutral and
   grayscale. Resolution: the review is a once-a-week *costume moment* — a small
   fixed palette of card gradients lives only in the review, while chrome stays
   native. Glass remains controls-only (the share button), never the card face.

## Options And Tradeoffs

### A. Compose cards from the existing 5-field review (no contract change)

UI-only: `CardComposer` builds cards from `WeeklyDigest` numbers and slices the
existing `changed`/`steady` strings across cards.

- ✅ Zero prompt/schema risk; ships fastest; TemplateWriter works unchanged.
- ❌ Captions weren't written *for* cards — sentences meant for a list read flat as
  a full-bleed card. No archetype, no per-card wit. The essay is the `paragraph`
  arm, which today competes with the arrays rather than complementing them.

### B. Card manifest + copy slots (prompt v6, strict schema) — recommended

Swift selects the deck and passes a manifest into the document ("this week has
cards: essay, top_app(Instagram), clock(23), reason("bored"), quote, resisted").
The model returns `essay` plus one `{title, caption}` per manifest entry, and one
`archetype` from a closed enum. Strict JSON schema, same relaxation ladder, lint
runs over every slot.

- ✅ Keeps the derive/phrase doctrine intact; card-shaped copy; archetype card with
  zero hallucination surface; TemplateWriter fills the same slots deterministically
  so the fallback deck is always valid; lab can rate decks with the existing rubric.
- ❌ New prompt version + schema migration; slightly larger output (~250–350 words
  across slots, still inside `max_tokens: 900`).

### C. Model-driven deck (model picks cards and stats)

- ✅ Maximum flexibility, occasional brilliance.
- ❌ Violates the founding doctrine (model as analyst), reintroduces hallucinated
  numbers the lint can only partially catch, makes the deck unpredictable for
  layout, and breaks the TemplateWriter floor. Rejected.

### Carousel mechanics

| Option | Notes |
| --- | --- |
| `TabView(.page)` | Simple, but page dots are small and customization is fought, not designed |
| Horizontal `ScrollView` + `.scrollTargetBehavior(.paging)` + `.scrollTransition` | Full control, parallax/scale transitions, iOS 17+; we target 26. **Recommended** |
| Vertical full-screen stories (auto-advance) | Highest Wrapped fidelity, highest cost; auto-advance fights "read the essay at your own pace." Defer |

### Share export

| Option | Notes |
| --- | --- |
| Rely on screenshots only | Free, but captures chrome and notch; no branding control |
| `ImageRenderer` per card → `ShareLink` (1080×1920) | Owned artifact, branding footer, works with every share-sheet target incl. Instagram. **Recommended** |
| Instagram pasteboard API / TikTok SDK | Undocumented / niche; revisit only if share metrics justify it |

## Recommendation

Ship **Option B** in four stages, each independently useful:

**Stage 1 — Card contract.** `CardDeck` types + `CardComposer` (deterministic,
evidence-gated selection) + prompt v6 + schema + lint extension. Lab-testable
against all 13 fixtures immediately.

**Stage 2 — The consumer view.** `WrappedReviewView`: hero essay card, paged
carousel, per-card gradients, closing card. First non-DEBUG review surface.

**Stage 3 — Sharing.** `ShareCardView` (export-tuned layout) + `ImageRenderer` +
`ShareLink`. Branding footer with wordmark and week label.

**Stage 4 — Plumbing.** `StoredReview` (the minimal slice of 0042: persist digest +
deck JSON per week), Sunday-evening notification via the `CheckInScheduler`
pattern, entry point on the mirror screen ("Your week is ready").

### The deck

Selection order, gates, and tone brief per card (hero always first, closer always
last; middle cards ranked by evidence strength, max 5):

| # | Card | Gate | Data | Tone brief |
| --- | --- | --- | --- | --- |
| 1 | **The Week** (hero essay) | always | essay slot (90–120 words) | The mirror speech. Threads, one verbatim quote, no verdict |
| 2 | **Main Character** (top app) | `apps[0].reaches ≥ 5` | reaches, opens, `comparison`, `topReason` | "Instagram. 34 reaches. Mostly because 'bored.'" Data deadpan |
| 3 | **The Witching Hour** (clock) | histogram peak ≥ 2× median | `peakHour`, histogram | Radial clock viz; "11pm. Every night. Like clockwork." |
| 4 | **In Your Own Words** (reason/quote) | substantive reflection exists | top reason + 1 selector-approved verbatim quote | The user's funniest self-aware line, framed as art |
| 5 | **Walked Away** (resistance) | `attempted+paused ≥ 3` | reaches − opens | The proud card. "9 times you turned around at the door" |
| 6 | **The Archetype** (closer) | always | enum pick + season stat | "Midnight Scroller." Shareable identity label; the meme card |

Archetype enum (~12, fixed in Swift, model selects one): Midnight Scroller, Morning
Checker, Boredom Artist, Door Turner (high resistance), Creature of Habit, Free
Spirit (no pattern), Repeat Customer, Weekend Warrior, The Ghost (light week), One
App Wonder, Channel Surfer, The Regular. Swift maps archetype → gradient + glyph.

```mermaid
flowchart TD
    D[WeeklyDigest] --> CC[CardComposer\ndeterministic gates]
    CC --> M[Card manifest\nkinds + numbers]
    M --> DD[DigestDocument v6\nmanifest appended]
    DD --> W[ReviewWriter]
    W --> S[CardCopy slots\nessay + titles + captions + archetype]
    S --> L[ReviewLint per slot]
    L -->|pass| DECK[CardDeck = manifest ⋈ copy]
    L -->|fail| T[TemplateWriter\nfills same slots]
    T --> DECK
    DECK --> V[WrappedReviewView]
    DECK --> R[ShareCardView → ImageRenderer]
```

```mermaid
sequenceDiagram
    actor U as User
    participant N as Sunday 7pm notification
    participant V as WrappedReviewView
    participant IR as ImageRenderer
    participant SS as Share sheet
    U->>N: taps "Your week is ready"
    N->>V: open hero card
    U->>V: reads essay (one screen)
    U->>V: swipes carousel (4-6 cards)
    U->>V: taps share on a card
    V->>IR: render ShareCardView 1080x1920\n(explicit colorScheme + sizeCategory)
    IR-->>V: UIImage
    V->>SS: ShareLink(Transferable image, SharePreview)
    SS-->>U: Instagram / Messages / Save
```

```mermaid
stateDiagram-v2
    [*] --> Collecting: week in progress
    Collecting --> Generating: Sunday close-out
    Generating --> Ready: deck passes lint
    Generating --> ReadyTemplate: lint fail → TemplateWriter deck
    Ready --> Viewed: user opens
    ReadyTemplate --> Viewed
    Viewed --> Shared: per-card export
    Viewed --> Archived: StoredReview persisted
    Archived --> [*]
```

### Visual language

- Cards are **full-bleed rounded rectangles (corner 24)** on the app's normal
  background — the card is loud, the chrome stays native.
- **One gradient per card kind** from a fixed 6-swatch review palette (dusk purple,
  ember, deep teal, midnight, moss, plum). Text is always white or near-white on
  gradients — the accent-on-accent rule generalized: *never tint text with the
  surface's own hue*.
- SF Rounded throughout; numbers get the `emphasizingNumbers` bold treatment,
  scaled up (the number is the hero on stat cards).
- Branding footer on every card face: small wordmark + `Week of Jul 20`. This is
  what makes a raw screenshot self-attributing.
- Share button floats *below* the card in a `GlassControl` — glass wraps controls,
  never data, and screenshots of the card stay clean.
- Verify on an **iOS 26 simulator** (glass renders wrong on 17; see memory note).

## Example Code

New contract (`AttentionMirror/Review/CardDeck.swift`):

```swift
/// Which cards this week has earned. Selected deterministically by CardComposer;
/// the model never chooses cards, only writes their copy.
enum CardKind: String, Codable, CaseIterable {
    case essay          // hero: the week in 90-120 words
    case topApp         // apps[0] stat card
    case clock          // peak-hour card
    case ownWords       // top reason + one verbatim quote
    case walkedAway     // resistance count
    case archetype      // closed-enum identity label (closer)
}

struct CardManifestEntry: Codable, Equatable {
    var kind: CardKind
    var app: String?        // topApp
    var peakHour: Int?      // clock
    var numbers: [Int]      // every numeral this card may use (lint scope)
}

struct CardCopy: Codable, Equatable {
    var kind: CardKind
    var title: String       // ≤ 6 words
    var caption: String     // ≤ 30 words; essay uses 90-120
}

struct CardDeck: Codable, Equatable {
    var weekEnding: String
    var manifest: [CardManifestEntry]
    var copy: [CardCopy]
    var archetype: String   // one of Archetype.allCases.rawValue
}
```

Deterministic selection (`AttentionMirror/Review/CardComposer.swift`):

```swift
struct CardComposer {
    static func manifest(for digest: WeeklyDigest) -> [CardManifestEntry] {
        var entries: [CardManifestEntry] = [.init(kind: .essay, numbers: [])]
        if let top = digest.apps.first, top.reaches >= 5 {
            entries.append(.init(kind: .topApp, app: top.app,
                                 numbers: [top.reaches, top.opens]))
        }
        if let peak = dominantHour(digest.hourHistogram) {   // ≥ 2× median
            entries.append(.init(kind: .clock, peakHour: peak, numbers: []))
        }
        if digest.reflections?.isEmpty == false {
            entries.append(.init(kind: .ownWords, numbers: []))
        }
        let resisted = digest.totalReaches - digest.totalOpens
        if resisted >= 3 {
            entries.append(.init(kind: .walkedAway, numbers: [resisted]))
        }
        entries.append(.init(kind: .archetype, numbers: []))
        return entries
    }
}
```

Share export, environment injected per the ImageRenderer pitfalls:

```swift
struct ShareCardImage: Transferable {
    let card: RenderedCard
    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.image)
    }
    @MainActor var image: Image {
        let renderer = ImageRenderer(
            content: ShareCardView(card: card)
                .frame(width: 360, height: 640)      // 9:16 layout space
                .environment(\.colorScheme, .dark)   // cards are dark-art; force it
                .environment(\.dynamicTypeSize, .large)
        )
        renderer.scale = 3                            // 1080x1920 export
        return Image(uiImage: renderer.uiImage ?? UIImage())
    }
}
// In WrappedReviewView, outside the card bounds:
ShareLink(item: ShareCardImage(card: card),
          preview: SharePreview("My week, mirrored", image: thumb)) {
    Label("Share", systemImage: "square.and.arrow.up")
}
.buttonStyle(GlassProminent())   // white label — never accent-on-accent
```

Prompt v6 additions (delta from v5, `Prompts/review-prompt-v6.txt`):

```
This week's deck is listed in the Cards block. Write copy for exactly those
cards and no others. Titles are six words or fewer. Captions are thirty words
or fewer, one thought each. The essay is 90 to 120 words and must stand alone
on a single screen. The reader will screenshot these cards and send them to
friends: write lines a person would be glad to share at their own expense.
Aim the joke at the behavior, never the person. The numbers do the roasting;
you stay deadpan. Choose one archetype from the Archetypes list. Never invent
a card, a number, or an archetype.
```

## Risks And Open Questions

- **Weekly fatigue is untested.** No weekly Wrapped precedent exists anywhere.
  Mitigations: decks vary by construction, one notification max, and the hero essay
  is still valuable when the novelty fades. Watch open-rate across weeks 1–6.
- **Snark calibration.** The line between "in on the joke" and "judged by an app"
  is thin and personal. The lint's coach-phrase ban covers one failure mode;
  meanness is the other. Add banned-phrase entries for shame vocabulary
  ("addicted", "wasted", "doomscroll", "guilty") and rate tone in the lab rubric
  before shipping. Open question: a user-facing tone dial (dry ↔ warm)?
- **Essay fit is device-dependent.** 90–120 words fits a 6.1" screen at Large type;
  accessibility sizes will overflow. Decision: cards pin to `.large` dynamic type
  (like most Wrapped-style surfaces) with the full text available in a plain
  scrolling fallback view — needs a VoiceOver pass regardless.
- **`maxWords` and slot linting.** `ReviewLint` currently lints one `allText`
  blob at 230 words. Per-slot caps (6/30/120) need lint support, and stray-number
  checks should scope to each card's `numbers` set from the manifest.
- **Quote consent.** `ownWords` puts the user's transcribed speech on a shareable
  image. The selector already excludes sensitive content, but a verbatim quote on
  an exported card is a new exposure surface. Default the quote card to
  view-only-then-confirm on first share? Open question for a taste pass.
- **Schema churn.** v6 adds a second response shape. Keep the 5-field
  `WeeklyReview` as the stored canonical record (0042) and treat card copy as an
  additive sibling, so history and lab comparisons stay stable across prompt
  versions.
- **ImageRenderer memory.** Render on demand per share tap, never the whole deck
  eagerly; 1080×1920 at scale 3 in a loop is an OOM pattern.

## Implementation Checklist

Stage 1 — contract:
- [x] Add `CardKind`, `CardManifestEntry`, `CardCopy`, `CardDeck`, `Archetype` in `AttentionMirror/Review/CardDeck.swift`
- [x] Add `CardComposer` with evidence gates + unit tests over all `DigestFixtures` weeks (including `first-week`, `hostile-labels`)
- [x] Append a Cards block + Archetypes list to `DigestDocument.render`
- [x] Write `Prompts/review-prompt-v6.txt`; register in `ReviewPrompt.versions`
- [x] Extend the OpenRouter strict schema with card slots + archetype enum; client-side caps in `decodeReview`
- [x] Extend `ReviewLint` to per-slot word caps, per-card `numbers` scoping, and shame-vocabulary bans
- [x] Teach `TemplateWriter` to fill the same slots deterministically (fallback deck)

Stage 2 — view:
- [ ] `AttentionMirror/Wrapped/WrappedReviewView.swift`: hero essay card + paged `ScrollView` carousel with `.scrollTargetBehavior(.paging)` and `.scrollTransition` scale/parallax
- [ ] Card face components: gradient system (6 swatches), `emphasizingNumbers` at display size, radial clock view for `.clock`, branding footer
- [ ] Deck preview mode in `ModelLabView` (render any lab result as the real carousel)

Stage 3 — share:
- [ ] `ShareCardView` export layout (360×640 @3x) with explicit environment injection
- [ ] `ShareCardImage: Transferable` + per-card `ShareLink` in a glass control outside the card bounds
- [ ] First-share confirmation for the `ownWords` card

Stage 4 — plumbing:
- [ ] `StoredReview` persistence (digest + review + deck JSON per week; minimal 0042 slice) and wire `lastHeadline`
- [ ] Weekly close-out + Sunday notification following `CheckIns/CheckInScheduler.swift`
- [ ] Entry point on the mirror screen; unviewed-review badge

## Validation Checklist

- [ ] All 13 digest fixtures produce a valid deck (AI and Template paths); `first-week` deck contains no comparison copy
- [ ] Every card kind renders inside one screen on 6.1" and 6.9" iOS 26 simulators; essay never clips at pinned type size
- [ ] `ReviewLint` passes on 20 lab generations across 3 models; zero shame-vocabulary hits; stray-number check catches a seeded violation
- [ ] Exported PNGs are 1080×1920, gradients and white text correct (dark-environment injection verified), legible at story size on a real device
- [ ] Share sheet shows Instagram/Messages targets and `SharePreview` thumbnail; save-to-Photos works
- [ ] Accent-on-accent audit: no card or control renders accent-on-accent; share button label is white on glass
- [ ] VoiceOver reads each card in order (title → caption → numbers); scrolling fallback reachable at accessibility type sizes
- [ ] Lab blind-rating round: card decks beat the current 5-field list rendering on the Tone and Fresh axes; TemplateWriter deck rated "acceptable floor"
- [ ] Screenshot of the on-screen hero card (no export) is self-attributing and chrome-free

## References

- Repo: `AttentionMirror/Review/` (WeeklyDigest, WeeklyReview, ReviewWriter, ReviewPrompt v1–v5, ReviewLint, ReflectionSelector, DigestDocument, ModelLabView), `AttentionMirror/DesignSystem/` (Theme, GlassControl), `AttentionMirror/CheckIns/CheckInScheduler.swift`
- Prior explorations: 0037 (insight gates), 0038 (AI weekly reviews doctrine), 0039 (writer stack), 0040 (quality lab), 0041 (reflection log), 0042 (history layer), 0043/0044 (entitlement server), 0007 (viral distribution, unbuilt)
- Spotify Wrapped UX teardown — uxplaybook.org/articles/spotify-wrapped-ux-design-lessons
- Wrapped psychology / personality-label analyses — medium.com/design-bootcamp (b4aa06c9b81f); medium.com/@oba2311 (emotion-led UX)
- Wrapped self-deprecation culture — cheezburger.com/30237959
- Gentler Streak Activity Recap — 9to5mac.com/2022/12/13/gentler-streak-activity-recap-action-button
- Duolingo Year in Review — blog.duolingo.com/duolingo-2020-year-in-review; androidauthority.com/duolingo-year-in-review-2025-3621782
- Strava Year in Sport — support.strava.com/en-us/articles/15401959
- Opal Focus Reports — opal.so/help/what-is-focus-report
- ImageRenderer environment pitfalls — developer.apple.com/forums/thread/741956; swiftwithmajid.com/2023/04/18/imagerenderer-in-swiftui
- ShareLink + Transferable — hackingwithswift.com/books/ios-swiftui/sharing-an-image-using-sharelink
- TikTok Share Kit — github.com/tiktok/tiktok-opensdk-ios

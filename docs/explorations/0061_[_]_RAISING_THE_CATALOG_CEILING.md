# Raising The Catalog Ceiling

> Scope: **iOS app catalog and the add-app surface.** macOS (`MacAppPicker`,
> which picks from *installed* apps by bundle id) and tracked sites
> (`TrackedSitesView`) stay out of scope, as they were in 0059.

## Problem Statement

0059 closed the custom-app door and said so plainly: the shipped catalog is
now "the **ceiling**" ([`SchemeRegistry.swift:9`](../../AttentionMirror/Core/SchemeRegistry.swift)).
An app not on the list cannot be tracked at all. That doc also promised the
sequel:

> The ceiling is deliberately silent for now; a more comprehensive solution
> comes later (Ananta, this pass).

This is that pass. Ananta:

> I want to make many more apps available to the user to enable mirrors for.
> Right now there is a very small subset available in the app flow. I imagine
> having like at least top 10 across social, porn, messaging, mail / ai, and
> like top 100 games. That is not a hard spec, just an illustration of what I
> feel is lacking. Is this something we can currently support? Do we need to
> scrape more urls?
>
> Also in order to support this, we will need some design changes on the add
> screen to let users find apps better. I imagine a search and perhaps category
> grouping, but open to your ideas.

Two questions, then. **Can the architecture take it?** And **what does the add
screen become** when the list stops fitting on a screen?

The ceiling today is 33 apps across 6 categories:

| Category | Count |
|---|---|
| Social & feed | 11 |
| Video | 6 |
| Messaging | 6 |
| Shopping | 4 |
| News & reading | 3 |
| Dating | 3 |

No porn. No mail. No AI. No games. Not one.

## Executive Summary

**Yes, the architecture can take it, and the reason is better than expected: a
URL scheme is not required to track an app.**

The scheme powers exactly one thing — the "Open Reddit" button's return trip.
[`Target.canDeepLink`](../../AttentionMirror/Model/Target.swift) is
`!urlScheme.isEmpty`, and `QuickReflectionView.openTarget()` falls straight
through to `finish()` when there isn't one. An app with an empty scheme is
fully trackable: it intercepts, it logs reaches, it charts, it appears in the
weekly review. You just return to it by hand.

So the answer to "do we need to scrape more urls?" is **no, not to ship the
apps**. Schemes are progressive enhancement, and should be treated as such
rather than as an entry requirement — which is also the honest treatment, since
the file already warns they "aren't published by Apple and can drift between
app versions."

The second surprise: **Apple's 50-entry `LSApplicationQueriesSchemes` cap does
not bind us.** That cap only governs `canOpenURL`, and this codebase never
calls it — a grep returns zero hits. The six schemes declared at
[`project.yml:174`](../../project.yml) are vestigial config that does nothing
today.

What *does* cost something per app:

| Per-app cost | Enforced by | Scales to 100s? |
|---|---|---|
| `SchemeRegistry.Entry` | — | Yes, it's a line of data |
| An `AppCode` case | `testEveryTrackedAppInTheRegistryHasAnAppCode` | **No — this is the real bottleneck** |
| An SF Symbol | — | **No — symbols run out of metaphors fast** |
| A verified URL scheme | — | Optional (see above) |
| A Shortcuts automation | The user's patience | **No — but the all-apps action already solves it** |

So the work is in four places, none of them the interception engine:

1. **The corpus vocabulary.** `AppCode` is 1:1 with the registry and a test
   enforces it. 100 games means 100 enum cases, a wire-schema change, and a
   sync-up with Chris. Recommended fix: let the long tail collapse to a small
   set of *category* codes instead of growing the enum per app.
2. **Iconography.** SF Symbols already strain at 33 (`gamecontroller.fill` is
   doing duty as Twitch). 0060 shipped the answer without knowing it: `AppRow`'s
   sand letter-monogram chip, which scales to any number of apps and ships no
   trademarked artwork.
3. **The add screen.** `TrackedAppsView` is one flat `Form` section with no
   search. So is `AskAppView`, the "which app did you open?" picker, which gets
   *worse* as the tracked set grows.
4. **Porn, specifically.** This is the one that needs a decision rather than an
   implementation, and it is discussed at length under Risks.

Recommended: **grow the catalog to roughly 120–150 apps as pure data, cap the
corpus enum with category codes, adopt monogram rows, and rebuild both pickers
around search-first with category sections underneath.** Do *not* pivot to
Apple's Screen Time API for this — it is the right long-term answer to a
different question, and it would cost the app its ability to name an app at all.

```mermaid
flowchart LR
    subgraph now["Today: 33 apps"]
        A["Flat Form list<br/>no search"]
    end
    subgraph next["This doc: ~150 apps"]
        B["Search-first picker<br/>+ category sections<br/>+ monogram rows"]
    end
    subgraph later["Possible future"]
        C["FamilyControls picker<br/>every app, opaque tokens,<br/>no names anywhere"]
    end
    now --> next
    next -.->|"a different product<br/>decision entirely"| later
```

## Current State In The Repository

### What actually binds an app to a reflection

This is the crux, and it is not what the catalog implies. The registry entry
is **metadata**; the binding is made by the user, by hand, inside Shortcuts.

```mermaid
sequenceDiagram
    participant U as User
    participant S as Shortcuts app
    participant AM as Attention Mirror
    participant T as Target app

    Note over U,S: Setup, once per app (AppSetupView's instructions)
    U->>S: New automation: "When Reddit is opened"
    U->>S: Run "Reflect Before Opening (Per App)"
    U->>S: Set the action's App field to the Reddit *Target*
    Note right of S: TargetAppEntity supplies that picker<br/>from TargetStore.tracked()

    Note over U,T: Every reach after that
    U->>T: Taps Reddit on the home screen
    S->>AM: Fires the intent with the Target's UUID
    AM->>U: The intercept
    U->>AM: "Open Reddit"
    AM-->>T: openURL("reddit://") — ONLY this step needs a scheme
    Note right of AM: No scheme? finish() instead.<br/>The reach is already recorded.
```

Everything above the last arrow works with an empty `urlScheme`. That is the
whole feasibility answer.

### The catalog

[`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift), 97
lines, 33 entries, a `Category` enum of 6 cases plus `.other`, and a `grouped`
helper the pickers use. Entries carry `name`, `scheme`, `symbol`, `category`.

The `.other` category exists but **no entry uses it** — it renders as "More"
and is currently dead weight.

### The corpus vocabulary is welded to the catalog

[`ResearchPayload.swift`](../../AttentionMirror/Core/ResearchPayload.swift)
defines `AppCode` as a closed enum, one case per registry app, and
[`TelemetryTests.swift:73`](../../AttentionMirrorTests/TelemetryTests.swift)
fails the build if they drift:

```swift
let missing = SchemeRegistry.known
    .map(\.name)
    .filter { AppCode(displayName: $0) == .other }
XCTAssertTrue(missing.isEmpty, "SchemeRegistry apps with no AppCode case: \(missing)")
```

That test is a good one and should survive. But it means **every catalog
addition is also a research-schema addition**, which is the single biggest
scaling cost in this whole exploration.

The enum already carries a warning that matters enormously for the porn
question:

> A published inference of the form "people reach for `<dating app>` at 11pm"
> borders an Art. 9 inference about sex life. These codes are collected because
> the registry tracks them; they are withheld from publication by the server's
> publishable views.

### The two pickers, both flat

| Surface | File | Shape | Search? |
|---|---|---|---|
| Add / manage apps | [`TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift) | One `Form` section, `ForEach(rows)` | No |
| "Which app did you open?" | [`ReflectionContainer.swift:99`](../../AttentionMirror/Reflection/ReflectionContainer.swift) | One `List` section | No |
| Shortcuts' App field | [`TargetAppEntity.swift`](../../AttentionMirror/Intents/TargetAppEntity.swift) | `suggestedEntities()` from `tracked()` | Shortcuts' own |

`TrackedAppsView` does not even use `SchemeRegistry.grouped` — it flattens
everything into a single section. The category metadata exists and is unused by
the surface that most needs it.

`AskAppView` is the sleeper problem. It appears **inside an interception**, at
the moment the user is trying to get into an app. It lists every tracked app in
one section. At 33 that is a scroll; at 100 it is a wall, in the worst possible
moment.

### The vestigial scheme declarations

```yaml
LSApplicationQueriesSchemes:
  - instagram
  - youtube
  - twitter
  - tiktok
  - reddit
  - fb
```

Six schemes, declared for a `canOpenURL` that does not exist in the codebase.
0059 noted "the whole `SelfOpen` guard" went dead; this looks like its residue.
Worth deleting under the no-remnants policy, and worth *not* growing.

### What 0060 already built for this

The design system shipped [`AppRow`](../../AttentionMirror/DesignSystem/AppRow.swift):
a sand chip with the app's first letter, name, trailing detail, chevron. It was
built for the home screen, but it is exactly the row a 150-app catalog needs —
no per-app artwork, no symbol metaphors to invent, and it already has both
appearances and a snapshot golden.

## External Research

### Apple's 50-scheme cap — real, and irrelevant here

`LSApplicationQueriesSchemes` has been capped at 50 entries since iOS 15, and
App Review additionally limits how many distinct schemes `canOpenURL` may probe
per user ([Cromulent Labs](https://cromulentlabs.wordpress.com/2016/01/15/explanation-of-canopenurl-changes-in-ios-9/),
[Apple Developer Forums](https://developer.apple.com/forums/thread/4650)). The
Launcher app is the well-known stress case: ~8,000 declared schemes, with Apple
permitting the declarations but limiting upfront probing to ~20.

None of this binds Attention Mirror, because the cap is a `canOpenURL`
constraint and the app only ever calls `openURL`. `openURL` on an
unregistered scheme simply fails quietly — which is precisely the existing,
documented behaviour.

### Screen Time / FamilyControls — the road not taken

The Apple-native way to cover *every* app is
`FamilyActivityPicker` plus `FamilyControls`/`DeviceActivity`/`ManagedSettings`
([Apple guide roundup](https://medium.com/@juliusbrussee/a-developers-guide-to-apple-s-screen-time-apis-familycontrols-managedsettings-deviceactivity-e660147367d7),
[Crunchy Bagel](https://crunchybagel.com/monitoring-app-usage-using-the-screen-time-api/)).
It solves the catalog problem completely — the user picks from their own
installed apps, no list to maintain, ever.

Three reasons it is the wrong tool *for this doc's problem*:

1. **Opaque tokens by design.** Selections come back as `ApplicationToken`s that
   deliberately never reveal which app they are. SwiftUI can render
   `Label(token)` to show the name and icon, but the *program* cannot read it.
   Every string in this product — "Why are you reaching for Reddit?", "You
   reached for Reddit 14 times today", the weekly review's prose, and the entire
   research corpus — depends on knowing the name.
2. **A privileged entitlement.** `com.apple.developer.family-controls` must be
   requested and approved, and 2026 reports describe multi-week delays against a
   stated two-day SLA ([Newly](https://newly.app/how-to/family-controls-entitlement),
   [Apple forums](https://origin-devforums.apple.com/forums/thread/821650)).
3. **A different interception model.** Shields, not a Shortcuts automation
   handing off to our own screen. That is a rewrite of the product's core loop,
   not a catalog change.

Worth revisiting if the product ever decides the corpus matters less than
coverage. Recorded here so the decision is deliberate rather than forgotten.

### Where scheme data actually comes from

There is no authoritative registry — Apple publishes none. In practice schemes
are gathered from each app's own documentation (deep-link/affiliate guides),
community lists, or by inspecting `CFBundleURLTypes` on a device. All three
drift. This reinforces treating the scheme as optional metadata rather than
scraping a large list of guesses and shipping them as fact.

## Key Findings

1. **A URL scheme is not required to track an app.** `canDeepLink` gates only
   the return trip. This is the finding that makes a 150-app catalog cheap.
2. **The `LSApplicationQueriesSchemes` cap does not apply**, because
   `canOpenURL` is never called. The six declared schemes are dead config.
3. **`AppCode` is the true ceiling**, not the registry. It is closed, welded to
   the catalog by a test, and part of a wire schema shared with the server and
   three published privacy copies.
4. **SF Symbols do not scale.** They are already strained; 100 games has no
   plausible symbol vocabulary. Monogram rows (`AppRow`, 0060) do scale.
5. **Per-app automations do not scale, but the all-apps action already exists.**
   `ReflectAllAppsIntent` covers many apps with one automation. A large catalog
   makes all-apps the default path, which in turn makes `AskAppView` the most
   important screen to redesign — and it is currently the least designed.
6. **`TrackedAppsView` ignores `SchemeRegistry.grouped`.** Category metadata is
   already there and unused.
7. **Porn is a policy decision, not an engineering one**, and the codebase has
   already reasoned about its near neighbour (dating) in Art. 9 terms.

## Options And Tradeoffs

### A. How big, and sourced how?

| Option | Apps | Pros | Cons |
|---|---|---|---|
| **A1. Curated ~150** | Top ~10–15 per category, ~10 categories | Every entry hand-checked; symbol/scheme quality stays high; one PR | Someone's favourite is still missing |
| **A2. Long tail ~500+** | Scraped App Store charts | Nearly everyone finds their app | Unverifiable schemes, name collisions, a corpus enum explosion, review risk on adult titles |
| **A3. Curated core + request** | ~150 + a "request an app" path | Covers the tail *socially* | 0059 explicitly weighed and declined a request surface |

**A1 recommended.** It answers the actual complaint ("a very small subset")
without turning the corpus into a taxonomy project. The user's illustrative
"top 100 games" is best read as *games should exist at all* — 15 games covers
the reaching-for-a-game behaviour the mirror studies; the 87th game does not
add insight proportional to its cost.

### B. What to do about `AppCode`

| Option | Shape | Pros | Cons |
|---|---|---|---|
| **B1. One case per app** | ~150 cases | No schema change; existing test holds | Enum sprawl; every catalog PR is a research PR; k-anonymity thins as cells fragment |
| **B2. Category codes for the tail** | Keep the ~33 named; add `gameOther`, `pornOther`, `mailOther`, `aiOther`… | Enum stays small; k-anonymity *improves* (fewer, fatter cells); the tail still contributes signal | Wire-schema change; server migration; three privacy copies; needs Chris |
| **B3. Named apps only in corpus** | New apps collapse to `.other` | Zero schema work | A whole category of behaviour vanishes from the research — the exact failure the sync test was written to prevent |

**B2 recommended.** It is the only option that grows the catalog without
either exploding the vocabulary or blinding the research. It also has a
precedent: the 0052 sync-up with Chris already established that corpus shape
changes are a two-party decision.

### C. Iconography

| Option | Pros | Cons |
|---|---|---|
| **C1. SF Symbol per app** | Status quo | No plausible symbols at scale; already strained |
| **C2. Monogram chip (`AppRow`)** | Ships today, scales infinitely, no trademark exposure, matches 0060 | Less instantly scannable than real icons |
| **C3. Bundled real icons** | Most scannable | Trademarked artwork; App Store risk; bundle size; ongoing maintenance |
| **C4. Symbol where good, monogram otherwise** | Best of both | Two visual languages in one list — exactly what 0060 spent five phases removing |

**C2 recommended**, and it deletes the `symbol` field's growth pressure. Keep
`symbol` on existing entries for the few places that still take a
`systemImage`, but stop requiring it for new ones.

### D. The add screen

| Option | Pros | Cons |
|---|---|---|
| **D1. Search only** | Simplest; best for "I know what I want" | Nothing to browse; no discovery of "oh, I should track that too" |
| **D2. Categories only** | Browsable | 10 sections of 15 is a long scroll |
| **D3. Search-first, categories beneath** | Fast path and discovery path; native iOS idiom | Slightly more to build |
| **D4. Search + "popular" shortcut set** | Fastest first-run | A second ranking to maintain |

**D3 recommended**, with `.searchable` over `SchemeRegistry.grouped` — the
grouping helper that already exists and is currently unused.

The same treatment must be applied to `AskAppView`, with one addition:
**most-recently-reached apps first**. During an interception the user almost
always wants an app they reach for often, and the store already knows which
those are.

```mermaid
flowchart TD
    subgraph add["Apps you track (browse)"]
        S1[".searchable"] --> R1["Results: flat, ranked"]
        S1 -.->|"empty query"| G1["Tracked (top)"]
        G1 --> G2["Social & feed"]
        G2 --> G3["Games"]
        G3 --> G4["… 10 categories"]
    end
    subgraph ask["Which app did you open? (interception)"]
        S2[".searchable"] --> R2["Results"]
        S2 -.->|"empty query"| Q1["Recently reached (top 5)"]
        Q1 --> Q2["Everything else tracked"]
    end
```

### E. Categories to add

Current: social, video, messaging, news, shopping, dating, other (unused).

Proposed additions, each with a corpus-code decision attached:

| Category | ~Count | Corpus treatment |
|---|---|---|
| Games | 15 | `gameOther` tail code |
| Mail | 6 | Named (Gmail, Outlook, Spark…) |
| AI & chat | 8 | Named (ChatGPT, Claude, Gemini…) — a genuinely new behaviour worth studying |
| Adult | 10 | **Collected, never published** (see Risks) |
| Finance & trading | 6 | Named — the "check the portfolio" reach is real |
| Sports scores | 5 | `sportOther` |

Also: retire `.other` as a category, or give it entries. A dead case in a
`CaseIterable` that drives UI is a small trap.

## Recommendation

Ship the catalog growth as data plus two picker rewrites, and treat the corpus
as a separate, negotiated change.

1. **Grow `SchemeRegistry` to ~150 entries across ~11 categories.** Schemes are
   optional; include one only when it has been verified on a device. Add a
   `scheme: ""` default so an entry can ship without one.
2. **Add category tail codes to `AppCode` (B2)** and keep the sync test, amended
   so an app in a tail-coded category satisfies it via its category rather than
   its own case.
3. **Adopt `AppRow` monograms** in both pickers.
4. **Rebuild `TrackedAppsView`** as search-first over `SchemeRegistry.grouped`,
   with tracked apps pinned to the top.
5. **Rebuild `AskAppView`** the same way, ranked by recent reaches.
6. **Delete `LSApplicationQueriesSchemes`** from `project.yml`.
7. **Do not add a request surface.** 0059 declined it deliberately; a 150-app
   catalog weakens the case further.

Sequencing matters: **steps 3–6 can ship before step 1.** The pickers are worth
rebuilding at 33 apps, and doing them first means the catalog growth is a pure
data commit landing on a surface already built to hold it.

```mermaid
flowchart LR
    P1["1. Pickers<br/>search + monogram"] --> P2["2. Corpus codes<br/>(needs Chris)"]
    P2 --> P3["3. Catalog data<br/>~150 entries"]
    P3 --> P4["4. Adult category<br/>(needs a policy call)"]
    P1 -.->|"independent"| P5["Delete dead<br/>LSApplicationQueriesSchemes"]
```

## Example Code

### An entry that ships without a scheme

```swift
struct Entry: Identifiable, Hashable {
    var id: String { scheme.isEmpty ? name : scheme }
    let name: String
    /// Optional. Powers ONLY the "Open <app>" return trip; an app with no
    /// scheme is fully trackable and simply returns the user by hand.
    /// Ship "" rather than a guess — a wrong scheme is a silent no-op that
    /// looks like a bug to the user.
    var scheme: String = ""
    /// Legacy. New entries use the monogram row instead (0060 AppRow).
    var symbol: String = "app.dashed"
    var category: Category = .other
}

// Games: no schemes, and none needed.
Entry(name: "Roblox",        category: .games),
Entry(name: "Candy Crush",   category: .games),
Entry(name: "Clash Royale",  category: .games),
```

### Tail codes, so the enum stops tracking the catalog 1:1

```swift
enum AppCode: String, Codable, CaseIterable, Sendable {
    // … the existing named cases stay exactly as they are …

    /// Category tails (0061). The catalog grew past the point where one case
    /// per app was sensible: 150 cases would fragment the corpus into cells
    /// too thin to clear k-anonymity, and make every catalog PR a research
    /// schema PR. An app in a tail-coded category reports its category.
    case gameOther, sportOther
    /// Collected, NEVER published. Same treatment as the dating codes above
    /// and for a stronger version of the same reason — see the server's
    /// publishable views, which are the only place withholding happens.
    case adultOther

    init(displayName: String?) { … }

    /// Tail-coded categories never report a per-app code.
    init(entry: SchemeRegistry.Entry) {
        switch entry.category {
        case .games:  self = .gameOther
        case .sports: self = .sportOther
        case .adult:  self = .adultOther
        default:      self = AppCode(displayName: entry.name)
        }
    }
}
```

### The sync test, amended rather than deleted

```swift
func testEveryTrackedAppInTheRegistryHasACorpusCode() {
    // Unchanged in spirit: an app must never fall through to `.other` by
    // accident. What changed is that a tail-coded category satisfies this
    // via its category code, so adding a game is no longer a schema change.
    let missing = SchemeRegistry.known
        .filter { AppCode(entry: $0) == .other }
        .map(\.name)
    XCTAssertTrue(missing.isEmpty,
                  "Registry apps with no corpus code: \(missing)")
}
```

### Search-first picker

```swift
private var results: [(category: SchemeRegistry.Category, entries: [Entry])] {
    guard !query.isEmpty else { return SchemeRegistry.grouped }
    let hits = SchemeRegistry.known.filter {
        $0.name.localizedCaseInsensitiveContains(query)
    }
    return hits.isEmpty ? [] : [(.other, hits)]
}

var body: some View {
    ScrollView {
        LazyVStack(spacing: 0) {
            ForEach(results, id: \.category) { group in
                SectionLabel(group.category.title)
                Card {
                    ForEach(Array(group.entries.enumerated()), id: \.element.id) { i, entry in
                        Button { open(entry) } label: {
                            AppRow(name: entry.name, detail: detail(entry))
                        }
                        .buttonStyle(.plain)
                        if i < group.entries.count - 1 {
                            CardDivider(inset: Tokens.rowDividerInset)
                        }
                    }
                }
            }
        }
    }
    .searchable(text: $query, prompt: "Search apps")
}
```

## Risks And Open Questions

### The adult category is the real decision in this doc

The request names porn explicitly, and it is the one item that cannot be
resolved by engineering judgement. What is known:

- **The product case is strong.** Compulsive reaching for porn is close to the
  centre of what this app exists to mirror back. Excluding it while including
  dating apps and TikTok is a defensible product stance, but not an obviously
  correct one.
- **The research case is the opposite.** `ResearchPayload.swift` already
  reasons that a published "people reach for `<dating app>` at 11pm" inference
  "borders an Art. 9 inference about sex life." For porn it does not border it;
  it is one. The mitigation that exists — collect, withhold at publish, via the
  server's `WHERE app_code NOT IN (...)` views — is available and proven.
- **A single tail code (`adultOther`) is stronger than per-app codes.** It keeps
  the behaviour visible in the corpus while making the *specific title*
  unlearnable even server-side.
- **The mirror shows app names on screen.** "You reached for `<title>` 14 times
  today" is on the home screen. Privacy is flat since 0054 — one `AppLock`
  switch, no per-target sensitivity — and this doc does **not** propose
  reopening that. But shipping adult titles makes the flat model a more
  load-bearing decision than it was, and it should be re-affirmed knowingly.
- **App Store review.** A catalog naming adult titles may affect the age rating
  and invite review questions, even though the app hosts no adult content. This
  needs checking before the entries are written, not after a rejection.

**Recommendation: ship the category, tail-code it, withhold it at publish, and
raise the age rating if review requires.** But this is Ananta's call, and it
should be made explicitly rather than arriving as a side effect of a catalog PR.

### Other open questions

- **Does a bigger catalog make per-app automations worse?** Yes, and the
  all-apps action is the answer — but that path currently costs a tap
  ("which app?") on *every* reach. At 150 apps that tap becomes the common case.
  Worth measuring whether all-apps should become the recommended setup, which
  would make `AskAppView` the most-used screen in the product.
- **k-anonymity with a longer tail.** More apps means thinner per-app cells.
  Tail codes help; the server's existing gate should be re-checked against a
  realistic 150-app distribution rather than assumed to hold.
- **Scheme drift at scale.** 33 schemes are already "worth re-verifying
  occasionally" and nobody does. At 150 this needs either a device-side
  verification pass or an explicit "we do not promise the return trip" stance.
  Shipping `scheme: ""` liberally is the honest default.
- **Name collisions in search.** "Messenger" vs "Facebook Messenger", "X" vs
  literally any query containing x. Ranking needs a prefix-match bias, not a
  bare `contains`.
- **Grandfathered custom targets** still exist from pre-0059 builds and must
  keep working through all of this.

## Implementation Checklist

**Phase 1 — the pickers (ships at 33 apps, no catalog change)**

- [ ] Rebuild `TrackedAppsView` on `ScrollView` + `Card` + `AppRow` + `SectionLabel`
- [ ] Drive it from `SchemeRegistry.grouped` instead of a flat list
- [ ] Add `.searchable` with prefix-biased ranking
- [ ] Pin tracked apps to a "Tracked" section at the top
- [ ] Rebuild `AskAppView` the same way, ranked by recent reaches
- [ ] Snapshot goldens for both, light and dark, empty/searching/results
- [ ] Delete `LSApplicationQueriesSchemes` from `project.yml`

**Phase 2 — the corpus (needs Chris)**

- [ ] Agree tail codes with Chris; record the decision in this doc
- [ ] Add `gameOther`, `sportOther`, `adultOther` (and any others agreed)
- [ ] Add `AppCode(entry:)` and amend the sync test
- [ ] Bump the wire `schema` version; server migration for the new codes
- [ ] Extend the server's withheld-code list to cover `adultOther`
- [ ] Update all three privacy copies in lockstep: `site/src/pages/privacy.md` §3,
      the in-app research disclosure, and `docs/RESEARCH_METHODOLOGY.md`

**Phase 3 — the catalog data**

- [ ] Add categories: games, mail, ai, finance, sports (and adult, pending the call)
- [ ] Make `Entry.scheme` default to `""`; document it as optional
- [ ] Add ~120 entries, schemes only where verified on device
- [ ] Retire or populate `Category.other`

**Phase 4 — the adult category (gated on a decision)**

- [ ] Confirm the App Store age-rating implication before writing entries
- [ ] Add entries with `adultOther` coding
- [ ] Re-affirm the flat privacy model in `CLAUDE.md` with this case named

## Validation Checklist

- [ ] An entry with `scheme: ""` can be tracked, intercepts, and charts; the
      confirmation's "Open" simply closes instead of deep-linking
- [ ] `testEveryTrackedAppInTheRegistryHasACorpusCode` passes with the tail codes
- [ ] A game reports `gameOther` in the corpus, never `.other`, never its title
- [ ] `grep -rn "canOpenURL" AttentionMirror/` stays empty after the
      `LSApplicationQueriesSchemes` deletion
- [ ] Search finds "Roblox" from "rob", and "Messenger" ranks above "Facebook"
      for the query "mess"
- [ ] `AskAppView` shows recently-reached apps first with no query typed
- [ ] Device test: the add screen at 150 entries scrolls at 60fps and
      Dynamic Type XXL does not clip a monogram row
- [ ] Device test: an interception with 150 tracked apps still resolves in
      one tap for a frequently-reached app
- [ ] The server's k-anonymity gate still withholds correctly against a
      simulated 150-app distribution
- [ ] `adultOther` never appears in any publishable view
- [ ] Grandfathered pre-0059 custom targets still track and still collapse to
      `.other`

## References

- [0059 — Catalog Only App Tracking](0059_[_]_CATALOG_ONLY_APP_TRACKING.md) — set the ceiling this doc raises
- [0060 — One Surface: A Design System And Dark Mode](0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md) — `AppRow`, `Card`, `SectionLabel`
- [0052 — the corpus and its two-party schema decisions](.) — precedent for syncing wire changes with Chris
- [`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift), [`ResearchPayload.swift`](../../AttentionMirror/Core/ResearchPayload.swift), [`TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift), [`ReflectionContainer.swift`](../../AttentionMirror/Reflection/ReflectionContainer.swift)
- [`docs/RESEARCH_METHODOLOGY.md`](../RESEARCH_METHODOLOGY.md) — the Art. 9 reasoning this doc extends to adult apps
- Apple: [`LSApplicationQueriesSchemes` limits](https://developer.apple.com/forums/thread/4650) · [canOpenURL changes in iOS 9](https://cromulentlabs.wordpress.com/2016/01/15/explanation-of-canopenurl-changes-in-ios-9/) · [Querying URL schemes](https://useyourloaf.com/blog/querying-url-schemes-with-canopenurl/)
- Screen Time APIs: [developer's guide](https://medium.com/@juliusbrussee/a-developers-guide-to-apple-s-screen-time-apis-familycontrols-managedsettings-deviceactivity-e660147367d7) · [monitoring app usage](https://crunchybagel.com/monitoring-app-usage-using-the-screen-time-api/) · [getting the entitlement](https://newly.app/how-to/family-controls-entitlement)

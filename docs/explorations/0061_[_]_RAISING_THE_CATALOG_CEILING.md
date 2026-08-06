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

**Yes. Schemes only, verified by hand, with a hook that tells us when one
breaks.** (Decisions below are Ananta's, this pass.)

An earlier draft of this doc proposed universal links (`https://reddit.com`) as
a second link type, on the grounds that they are free to source. That is
declined: **custom schemes only.** The scheme is the precise instrument —
`reddit://` means "the Reddit app" and nothing else — while a universal link
only reaches the app if it claims the domain *and* the user has not previously
sent that domain to Safari, a preference we can neither read nor reset. Every
entry gets a scheme, checked by hand before it ships. If an app turns out to
have no scheme, or a scheme dies, that is the moment to revisit — not before.

**The failure hook exists and costs one line.** `UIApplication.open`'s
completion handler reports `false` when no installed app claims the scheme, and
SwiftUI's `openURL(url) { accepted in … }` surfaces the same Bool.
`openTarget()` currently discards it: `openURL(url) { _ in finish() }`. Capture
it, record a `FailureCode`, and a dead scheme becomes a ledger row instead of a
silent dead button — using the operational failure ledger the app already has.

**Apple's 50-entry `LSApplicationQueriesSchemes` cap does not bind us**, because
it governs `canOpenURL`, which this codebase never calls (verified: zero hits
across all targets). The six schemes declared at
[`project.yml:174`](../../project.yml) are vestigial and should be deleted.
Coverage is capped by how many schemes we are willing to check by hand, and
nothing else.

What costs something per app:

| Per-app cost | Enforced by | Scales to 100s? |
|---|---|---|
| `SchemeRegistry.Entry` | — | Yes, it's a line of data |
| A custom scheme, hand-checked | Ananta, before it ships | Yes, but it is the per-app labour |
| An `AppCode` case | `testEveryTrackedAppInTheRegistryHasAnAppCode` | Yes — one case per app, by decision |
| An SF Symbol | — | Poorly, but deferred to design |
| A Shortcuts automation | The user's patience | Unaffected — users track a handful |

So the work is in five places, none of them the interception engine:

1. **The failure hook.** `openTarget()` discards the Bool that says whether the
   app opened. Capture it, record a `FailureCode` naming the app, and tell the
   user instead of dismissing into silence.
2. **The corpus vocabulary.** `AppCode` is already 1:1 with the registry (33
   cases, 33 entries) and a test enforces it. So "one code per app" is the
   **status quo, not a change** — the only decision here was declining a
   bucketing scheme this doc had proposed. The work is mechanical: ~170 more
   cases, a schema-version bump, and a server migration.
3. **Iconography.** Deferred (Ananta, this pass): SF Symbols stay for now and
   design revisits later. Recorded because it will strain — `gamecontroller.fill`
   is already doing duty as Twitch, and 25 games have no distinguishable
   symbols between them — but it blocks nothing.
4. **The add screen.** `TrackedAppsView` is one flat `Form` section with no
   search, and it is the only surface that has to hold the whole catalog. The
   *tracked* set stays small — a typical user wants a handful — so every other
   picker is unaffected by catalog size.
5. **Adult apps turn out to be a non-task.** Apple bans pornography from the
   App Store, so there is nothing to catalog; the reach is already trackable as
   a *site*, and web reaches never enter the corpus at all. What is left is a
   copy decision about whether to mention it.

Recommended: **add the failure hook, rebuild the add screen search-first,
then grow the catalog to ~175–200 hand-checked schemes with one
corpus code each.** Do *not* pivot to Apple's Screen Time API for this — it
is the right long-term answer to a different question, and it would cost the
app its ability to name an app at all.

```mermaid
flowchart LR
    subgraph now["Today: 33 apps"]
        A["One scheme, unverified<br/>flat list, no search"]
    end
    subgraph next["This doc: ~175-200 apps"]
        B["Scheme, failure logged<br/>search-first add screen"]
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

Everything above the last arrow works with an empty `urlScheme` — the reach is
already recorded by then. That is why the catalog can grow *at all*. But the
last arrow is the one the user feels: pressing "Open Reddit" and landing
nowhere is the difference between a tool and a toy, which is why this doc
treats full link coverage as in scope rather than optional.

The call site throws away the one piece of information that would let it try
harder ([`QuickReflectionView.openTarget()`](../../AttentionMirror/Reflection/QuickReflectionView.swift)):

```swift
if target.canDeepLink, let url = URL(string: target.urlScheme) {
    openURL(url) { _ in finish() }   // <- the Bool says whether it opened
    return
}
```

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

Apple publishes no registry, and a sandboxed app cannot read another app's
`CFBundleURLTypes`. Schemes come from each app's own deep-link documentation,
from community lists, or from inspection.

**The community lists are where the schemes come from.** They are the source —
just not the *authority*. The distinction that matters: copy a scheme from a
list and ship it, and the first person to find out it is wrong is a user
pressing a dead button. Copy it, open it once on a device, and it is verified.
The lists turn "find a scheme" into "confirm a scheme," which over ~200 apps is
the difference between a research project and an afternoon:

- [Tanaschita/ios-known-url-schemes-and-universal-links](https://github.com/Tanaschita/ios-known-url-schemes-and-universal-links)
- [bhagyas/app-urls](https://github.com/bhagyas/app-urls) — long, cross-platform
- [phynet/iOS-URL-Schemes](https://github.com/phynet/iOS-URL-Schemes) — older, broad
- [Shortcuts-oriented reference lists](https://gist.github.com/roachhd/c5d9c9dee45c73568daff94b343f5170)
  — the most useful for games, because Shortcuts users maintain them for
  exactly our use case

So: pull candidates from the lists freely, then confirm each on a device
before it ships (decided). Nothing here says avoid them — only that a list
entry is a lead, not a fact.

## Key Findings

1. **A URL scheme is not required to *track* an app** — `canDeepLink` gates
   only the return trip — but the return trip is what the user feels, so full
   link coverage is treated here as in scope, not optional.
2. **`openURL`'s completion already reports success and the code discards it.**
   That Bool is the failure hook, and `FailureLog` is the place to put it.
3. **Universal links were considered and declined.** Free to source, but they
   only reach the app if it claims the domain and the user has not previously
   sent that domain to Safari — a preference we cannot read. A hand-checked
   scheme is strictly more predictable.
4. **The `LSApplicationQueriesSchemes` cap does not apply**, because
   `canOpenURL` is never called. The six declared schemes are dead config.
5. **`AppCode` is the true ceiling**, not the registry. It is closed, welded to
   the catalog by a test, and part of a wire schema shared with the server and
   three published privacy copies.
6. **SF Symbols do not scale, and that is accepted for now.** Already strained
   at 33; 25 games have no distinguishable vocabulary. Deferred to design —
   names carry the identification in a search-first list.
7. **Catalog size and tracked-set size are different numbers, and only the
   first one grows.** A bigger catalog is a bigger menu, not a bigger meal:
   users track a handful (Ananta: "I only want 6"). `AskAppView` and the
   Shortcuts App field both list *tracked* apps, so they are unaffected. This
   corrects an earlier draft of this doc, which wrongly predicted `AskAppView`
   would become the product's most-used screen.
8. **`TrackedAppsView` ignores `SchemeRegistry.grouped`.** Category metadata is
   already there and unused.
9. **Porn is a policy decision, not an engineering one**, and the codebase has
   already reasoned about its near neighbour (dating) in Art. 9 terms.

## Options And Tradeoffs

### A. How big, and sourced how?

| Option | Apps | Pros | Cons |
|---|---|---|---|
| **A1. Curated ~150** | Top ~10–15 per category | Every entry hand-checked | Leaves the stated ask (100 games) unmet |
| **A2. Full coverage ~175–200** | Top ~10–20 per category **plus ~25 games** | Meets the ask; the long tail is where compulsive reaching actually lives | More link data to source and keep alive |
| **A3. Scraped ~1000+** | App Store charts wholesale | Nobody is ever missing | Unverifiable at that volume; name collisions; a catalog nobody has read |

**A2 recommended**, matching the request as stated. The reason it is affordable
is the split sourcing: the ~150 non-game apps come from their websites
(universal links, no scraping), and the ~25 games come from the community
Shortcuts lists (custom schemes, scraped once and then allowed to degrade
gracefully via the chain).

The honest caveat: **games are the weakest link coverage and always will be.**
A game with neither a claimed domain nor a published scheme still tracks
perfectly — it just closes the intercept instead of launching. That is a
reasonable floor, and the chain makes it the exception rather than the norm.

### A′. Knowing when a scheme dies

Schemes are the only link type (decided). They are also undocumented and drift
between app versions, so the question is not "how do we avoid a bad scheme" but
"how do we find out about one."

| Option | Shape | Pros | Cons |
|---|---|---|---|
| **A′1. Nothing, as today** | `openURL(scheme)`, result discarded | Zero work | A dead scheme is a dead button and nobody ever learns |
| **A′2. Ledger row only** | `FailureCode.targetOpenFailed`, silent UI | Nothing interrupts the user | The user taps and nothing happens, which is the most confusing outcome available |
| **A′3. Ledger row + tell the user** | Both | The failure is legible to us *and* to the person it happened to | Copy has to be written carefully so it does not read as the user's fault |

**A′3 decided** (Ananta, this pass). Both halves:

**The ledger.** [`FailureLog`](../../AttentionMirror/Core/FailureLog.swift) is
already a closed vocabulary of dotted codes, already surfaced in Diagnostics,
and already crosses the network in the operational stream (0052). A new
`target.open_failed` fits it exactly, and **the row names the app** (decided) —
without that the signal is "a scheme died somewhere," which is useless for
repair. The operational stream gains app identity, but the research stream
carries per-app codes anyway by the decision above, so nothing new about the
user is revealed and `AppCode` is the right closed vocabulary to reuse.

**The message.** A failed open is a failed UX, and silence is worse than a
sentence: the user pressed a button and the app did nothing. Two rules for it:

1. **Do not call `finish()` on failure.** Dismissing the intercept after a
   failed open drops the user somewhere with no explanation — the mystery,
   compounded. Stay on the screen and swap the message in where the action was.
2. **Own the failure.** "We couldn't open Reddit," not "Reddit failed to open"
   and certainly not anything implying the user did something wrong. The cause
   is our stale catalog roughly every time.

The remaining way forward is already on screen: the mirror link, and the
header's close button. The user's words are saved either way, and the reach was
recorded when the screen appeared, so nothing is lost but the shortcut.

```mermaid
flowchart TD
    Tap["User taps 'Open Reddit'"] --> Try["open(reddit://)"]
    Try -->|accepted| Done["App opens"]
    Try -->|declined| Log["FailureLog.record(.targetOpenFailed, app: .reddit)"]
    Log --> Msg["Stay on screen; replace the action with<br/>'We couldn't open Reddit.'"]
    Msg --> User["User closes, or taps through to the mirror"]
```

The same path covers "Skip & Open", which calls `openTarget()` too — and where
staying put matters even more, since there is no confirmation screen behind it
to fall back to.

### B. What to do about `AppCode`

| Option | Shape | Pros | Cons |
|---|---|---|---|
**First, the fact this section was missing:** there are **no buckets today**.
`AppCode` has 33 cases for 33 registry entries, one each, plus `.other` for
anything off-registry. One-code-per-app is what already ships.

| Option | Shape | Pros | Cons |
|---|---|---|---|
| **B1. Keep 1:1 (status quo)** | ~200 cases | No new concepts; the existing sync test keeps working unchanged; full per-app resolution | Long enum; a schema bump and a server migration; thin apps fall below the publication threshold |
| **B2. Introduce buckets** | `gameOther`, `adultOther`… | Smaller enum; fatter, more publishable cells | A new concept, and it loses per-app resolution exactly where the interesting behaviour is |
| **B3. Named apps only** | New apps collapse to `.other` | No schema work | A whole category of behaviour vanishes — the failure the sync test exists to prevent |

**B1 decided** (Ananta, this pass): keep the model exactly as it is. A bucket
would be a permanent loss of resolution to buy a temporary gain in
publishability — an app too thin this year may not be next year, whereas
`gameOther` can never be un-bucketed retroactively. It is acceptable that some
apps never clear the publication bar.

The consequence to accept knowingly: **the corpus will have a long tail of
codes that are collected but never published.** That is not waste; it is the
same shape as the dating codes today, which are collected and withheld. It does
mean the published slice is a *biased* view — the popular apps — and any
writing about the corpus should say so rather than implying full coverage.

### C. Iconography — deferred

**Decided: no change.** SF Symbols stay; design picks this up later. Recorded
only so the constraint is on the table when they do:

| Option | Pros | Cons |
|---|---|---|
| **C1. SF Symbol per app (status quo)** | Ships today | No plausible distinct symbols across 25 games; already strained at 33 apps |
| **C2. Monogram chip (`AppRow`, 0060)** | Scales infinitely; no trademark exposure | Less scannable than a real icon |
| **C3. Bundled real icons** | Most scannable | Trademarked artwork; bundle size; ongoing maintenance |

The practical consequence of C1 at 200 apps is that many entries share a
symbol, so the *name* does all the identifying work. That is survivable —
search-first browsing means people read rather than scan — and it is why the
add-screen rebuild matters more than the icon question.

### D. The add screen

| Option | Pros | Cons |
|---|---|---|
| **D1. Search only** | Simplest; best for "I know what I want" | Nothing to browse; no discovery of "oh, I should track that too" |
| **D2. Categories only** | Browsable | 10 sections of 15 is a long scroll |
| **D3. Search-first, categories beneath** | Fast path and discovery path; native iOS idiom | Slightly more to build |
| **D4. Search + "popular" shortcut set** | Fastest first-run | A second ranking to maintain |

**D3 recommended**, with `.searchable` over `SchemeRegistry.grouped` — the
grouping helper that already exists and is currently unused.

`AskAppView` does **not** need the same treatment. It lists tracked apps, and
that set stays small no matter how big the catalog gets — it is a menu of the
six apps you chose, not of the two hundred you didn't. Worth revisiting only if
someone actually tracks dozens; a recently-reached sort is the cheap fix if so.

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
        Q1["Unchanged: the handful you track"]
    end
```

### F. The proposed catalog, by category

~195 entries. **Every scheme still needs hand-confirming** — this is the
to-check list, not a verified one. Existing entries are marked ·, everything
else is new.

**Social & feed (16)** — · Instagram · TikTok · X · Reddit · Facebook ·
Threads · Snapchat · Pinterest · LinkedIn · Tumblr · BeReal, Bluesky,
Mastodon, Nextdoor, Quora, RedNote (Xiaohongshu)

Lemon8 was cut (2026-08-04): it spiked alongside RedNote during the January
2025 TikTok-ban scare and, unlike RedNote, did not hold on. Anyone still using
it is reachable through TikTok, which is covered.

Deliberately **not** expanded much further. The apps that own compulsive
feed-reaching are already all here, and the long tail (Clubhouse, Truth Social,
9GAG — cut from the first draft) adds catalog length without adding anyone's
actual habit. Social is the category where the top ten genuinely is the
category.

**Video & streaming (15)** — · YouTube · Netflix · Twitch · Disney+ · Hulu,
Prime Video, Max, Apple TV, Peacock, Paramount+, Crunchyroll, Kick, Vimeo,
Plex, Tubi

**Music & audio (10, new category)** — · Spotify (moved out of Video, where it
never belonged), Apple Music, YouTube Music, SoundCloud, Audible, Pocket Casts,
Overcast, Amazon Music, Tidal, Pandora

**Messaging (13)** — · WhatsApp · Messenger · Telegram · Discord · Slack ·
iMessage, Signal, WeChat, LINE, KakaoTalk, Viber, Microsoft Teams, GroupMe

**Mail (8, new)** — Gmail, Outlook, Apple Mail, Spark, Proton Mail, Superhuman,
Yahoo Mail, HEY

**AI & chat (10, new)** — ChatGPT, Claude, Gemini, Grok, Perplexity, Microsoft
Copilot, DeepSeek, Meta AI, Character.AI, Replika

**News & reading (15)** — · Apple News · Substack · Medium, NYT, Washington
Post, BBC News, The Guardian, Flipboard, Feedly, Pocket, Kindle, Libby, Google
News, Apple Books, Wikipedia

**Games (31, new)** — *Return-loop games:* Candy Crush Saga, Royal Match,
Monopoly Go, Coin Master, Gardenscapes, Homescapes, Toon Blast, Township, Hay
Day, Clash of Clans, Clash Royale, Brawl Stars, Pokémon GO, Genshin Impact,
Honkai Star Rail, Marvel Snap, Dice Dreams, Solitaire Grand Harvest, Bingo
Blitz, 8 Ball Pool, Words with Friends, Chess.com, NYT Games, Subway Surfers.
*Session games:* Roblox, Minecraft, Fortnite, Call of Duty Mobile, PUBG Mobile,
Free Fire, Among Us

**Both kinds, on purpose.** An earlier draft of this doc excluded the session
games — Fortnite, Minecraft, CoD Mobile — on the grounds that nobody reaches
for them fourteen times a day, so they would contribute nothing to a product
about reaching. That reasoning was wrong, and worth recording as wrong
(Ananta): **the intercept's value is not proportional to reach frequency.**
Pausing before a three-hour session is plausibly worth more than pausing before
a thirty-second feed check. Ranking by how often an app is opened confused the
*measurement* with the *intervention*.

The two kinds do behave differently in the mirror, and that is worth knowing
rather than hiding:

- **Return-loop games** (timers, daily logins, streaks) produce exactly the
  open-close-open-again pattern the charts are built for. Candy Crush at 14
  reaches reads correctly.
- **Session games** produce few reaches and a lot of elapsed time. Fortnite at
  2 reaches is a smaller number than Candy Crush at 14, and that is fine.

An earlier pass of this doc filed that second point as a limitation to solve.
It is not one (Ananta): **the unit of this product is the reach, not the
time.** The thing being made conscious is the moment of turning to the phone
and what the person was looking for. Two seconds on Reddit and three hours on
Fortnite are the same event by that measure, because the reach is the thing,
and 0054 removed duration tracking for exactly this reason rather than as a
sacrifice.

**Shopping (13)** — · Amazon · eBay · Temu · Shein, Etsy, Walmart, Target,
AliExpress, Depop, Poshmark, Vinted, Mercari, StockX

**Finance & trading (12, new)** — Robinhood, Coinbase, Webull, E*TRADE,
Fidelity, Cash App, Venmo, PayPal, Binance, Crypto.com, Revolut, Monzo

**Sports (8, new)** — ESPN, The Athletic, Bleacher Report, Sofascore, FotMob,
theScore, NFL, NBA

**Gambling, betting & prediction markets (13, new)** — DraftKings, FanDuel,
bet365, Stake, BetMGM, Caesars Sportsbook, ESPN Bet, Fanatics Sportsbook,
PrizePicks, Underdog Fantasy, Sleeper, **Polymarket**, **Kalshi**

Prediction markets sit here rather than in Finance deliberately. Legally
Polymarket and Kalshi are event-contract venues regulated as derivatives, not
as bookmakers — but this catalog groups by *what the reaching feels like*, and
refreshing a market you have a position in is the same loop as refreshing a
bet. The boundary is genuinely porous in both directions: Robinhood now sells
event contracts too, and stays under Finance because that is still its primary
identity. Anyone browsing for one will find the other two rows away.

**Dating (11)** — · Tinder · Hinge · Bumble, Grindr, Feeld, OkCupid, Match,
Raya, Coffee Meets Bagel, Happn, Scruff

**Habit & streak (5, new)** — **Duolingo**, Strava, MyFitnessPal, Finch, Apple
Fitness

The single biggest omission in the first draft was Duolingo. Its streak is
probably the most effective compulsion loop shipped in consumer software, and
it is *not* a game in the sense the games section means — nobody plays it, they
answer it, daily, from guilt. Strava is a social feed wearing running shoes.
These do not fit any existing category, which is itself a sign they belong.

**Food delivery (5, new)** — DoorDash, Uber Eats, Deliveroo, Just Eat,
Instacart

Ordering food is a genuine compulsive-reach loop — browsing when not hungry,
re-checking an order's progress every ninety seconds — and it is one of the few
where the reach has a direct cost attached. Split out of Shopping rather than
buried in it, because the behaviour is nothing like buying a lamp.

**Browsing & lurking (4, new)** — Zillow, Redfin, Rightmove, Autotrader

"Zillow surfing" is a named behaviour for a reason. Nobody is buying a house
fourteen times; they are looking at houses they will not buy, which is exactly
the aimless reach this product mirrors back.

**Adult (0 apps — see below)**

#### Why the adult category has no apps in it

**Apple does not allow pornography on the App Store.** Pornhub, XVideos,
xHamster and the rest have no iOS apps to deep-link into; OnlyFans and Fansly
are web products with no native iOS client either. There is essentially nothing
to put in an adult *app* category, and that is a platform fact rather than a
choice this doc is making.

The adult reach is real and worth mirroring, and the app **already supports
it** — as a tracked **site**, through the Safari extension and
[`TrackedSitesView`](../../AttentionMirror/Targets/TrackedSitesView.swift),
where the user types any domain they like. No catalog entry needed, and none
possible.

That route is also *stronger* on privacy than the withhold list this doc spent
several passes designing. Web reaches are excluded from the research payload
outright at [`ResearchPayload.swift:137`](../../AttentionMirror/Core/ResearchPayload.swift)
(`r.webTarget == nil && r.target != nil`), so an adult site never reaches the
corpus at all — nothing to withhold, no codes to add, no server list to keep in
step. The Art. 9 problem does not need solving because the data never leaves
the device.

**So the adult decision simplifies to: nothing to build.** What remains is a
docs/onboarding question — do we *tell* people that adult sites are trackable
via the Safari extension, and if so, where? That is worth deciding, and it is a
copy decision rather than an engineering one.

#### Two notes on the dating additions

- **Grindr and Scruff are more sensitive than the three already shipped.**
  Tinder, Hinge and Bumble are orientation-neutral; Grindr and Scruff are not,
  so a reach for one is close to a direct Art. 9 inference about sexual
  orientation rather than an indirect one about sex life. They belong on the
  withhold list from the moment they are added — which the existing dating
  policy already does, but for a weaker reason than applies to them.
- Adding eight dating apps roughly quadruples that category, which makes the
  server's withheld-code list the single most important thing to keep correct
  in this whole change.

### G. Candidate schemes — the verification worklist

**Read this before using the table.** I cannot test any of these. Nothing below
is verified; it is a starting point for the device pass, tiered by how much I
would trust it:

| Tier | Meaning |
|---|---|
| **✓** | Already shipping in `SchemeRegistry` — presumed working, still worth a re-check |
| **H** | Widely documented; I would expect it to work |
| **M** | Commonly cited; plausible, check it |
| **?** | **I do not know it. Do not ship the guess.** Look it up |

The `?` rows are the honest half of this table. Guessing `candycrush://` from
the app's name would produce something that looks like data and is probably
wrong, which is worse than an empty cell — it turns "find this scheme" into
"disprove this scheme." Games are almost entirely `?`, and the Shortcuts
community lists are the right place to start on them.

**Social & feed** — Instagram `instagram://` ✓ · TikTok `tiktok://` ✓ · X
`twitter://` ✓ · Reddit `reddit://` ✓ · Facebook `fb://` ✓ · Threads
`barcelona://` ✓ · Snapchat `snapchat://` ✓ · Pinterest `pinterest://` ✓ ·
LinkedIn `linkedin://` ✓ · Tumblr `tumblr://` ✓ · BeReal `bereal://` ✓ ·
Nextdoor `nextdoor://` M · Quora `quora://` M · RedNote `xhsdiscover://` M ·
Bluesky ? · Mastodon ? (client-dependent) · Lemon8 ?

**Video & streaming** — YouTube `youtube://` ✓ · Netflix `nflx://` ✓ · Twitch
`twitch://` ✓ · Disney+ `disneyplus://` ✓ · Hulu `hulu://` ✓ · Apple TV
`videos://` M · Prime Video `aiv://` M · Max `hbomax://` M · Crunchyroll
`crunchyroll://` M · Vimeo `vimeo://` M · Plex `plex://` M · Peacock ? ·
Paramount+ ? · Kick ? · Tubi ?

**Music & audio** — Spotify `spotify://` ✓ · Apple Music `music://` H · Apple
Books `ibooks://` H · SoundCloud `soundcloud://` M · Audible `audible://` M ·
Overcast `overcast://` M · Tidal `tidal://` M · Pandora `pandora://` M ·
YouTube Music ? · Pocket Casts ? · Amazon Music ?

**Messaging** — WhatsApp `whatsapp://` ✓ · Messenger `fb-messenger://` ✓ ·
Telegram `tg://` ✓ · Discord `discord://` ✓ · Slack `slack://` ✓ · iMessage
`sms://` ✓ · WeChat `weixin://` H · LINE `line://` H · Signal `sgnl://` M ·
Viber `viber://` M · Teams `msteams://` M · KakaoTalk `kakaotalk://` M ·
GroupMe ?

**Mail** — Gmail `googlegmail://` H · Outlook `ms-outlook://` H · Spark
`readdle-spark://` M · Proton Mail `protonmail://` M · Yahoo Mail `ymail://` M ·
Apple Mail `message://` M (opens the app; `mailto:` composes) · Superhuman ? ·
HEY ?

**AI & chat** — **all `?`.** ChatGPT, Claude, Gemini, Grok, Perplexity,
Copilot, DeepSeek, Meta AI, Character.AI, Replika. Too new and too undocumented
for me to offer anything but name-guesses, and this is the category where a
wrong guess is most likely: several of these ship under a vendor-prefixed
scheme rather than the product name.

**News & reading** — Apple News `applenews://` ✓ · Substack `substack://` ✓ ·
Medium `medium://` ✓ · NYT `nytimes://` M · BBC News `bbcnews://` M · Flipboard
`flipboard://` M · Feedly `feedly://` M · Pocket `pocket://` M · Kindle
`kindle://` M · Wikipedia `wikipedia://` M · Washington Post ? · Guardian ? ·
Libby ? · Google News ?

**Games** — Roblox `roblox://` M · Minecraft `minecraft://` M · **everything
else `?`**: Candy Crush Saga, Royal Match, Monopoly Go, Coin Master,
Gardenscapes, Homescapes, Toon Blast, Township, Hay Day, Clash of Clans, Clash
Royale, Brawl Stars, Pokémon GO, Genshin Impact, Honkai Star Rail, Marvel Snap,
Dice Dreams, Solitaire Grand Harvest, Bingo Blitz, 8 Ball Pool, Words with
Friends, Chess.com, NYT Games, Subway Surfers, Fortnite, Call of Duty Mobile,
PUBG Mobile, Free Fire, Among Us.

Game schemes are the least documented corner of this whole exercise. Supercell,
King and Playrix titles in particular tend to use internal identifiers rather
than the product name.

**Shopping** — Amazon `com.amazon.mobile.shopping://` ✓ · eBay `ebay://` ✓ ·
Temu `temu://` ✓ · Shein `shein://` ✓ · Etsy `etsy://` M · Walmart `walmart://`
M · Target `target://` M · AliExpress `aliexpress://` M · Poshmark ? · Depop ? ·
Vinted ? · Mercari ? · StockX ?

**Finance & trading** — Robinhood `robinhood://` M · Coinbase `coinbase://` M ·
Cash App `cashme://` M · Venmo `venmo://` M · PayPal `paypal://` M · Revolut
`revolut://` M · Binance ? · Crypto.com ? · Webull ? · E*TRADE ? · Fidelity ? ·
Monzo ?

**Sports** — ESPN `sportscenter://` M · NBA ? · NFL ? · The Athletic ? ·
Bleacher Report ? · Sofascore ? · FotMob ? · theScore ?

**Gambling & prediction markets** — **all `?`.** DraftKings, FanDuel, bet365,
Stake, BetMGM, Caesars, ESPN Bet, Fanatics, PrizePicks, Underdog, Sleeper,
Polymarket, Kalshi.

**Dating** — Tinder `tinder://` ✓ · Hinge `hinge://` ✓ · Bumble `bumble://` ✓ ·
Grindr `grindr://` M · OkCupid `okcupid://` M · Match ? · Feeld ? · Raya ? ·
Coffee Meets Bagel ? · Happn ? · Scruff ?

**Habit & streak** — Duolingo `duolingo://` M · Strava `strava://` M ·
MyFitnessPal `mfp://` M · Apple Fitness ? · Finch ?

**Food delivery** — DoorDash `doordash://` M · Uber Eats `ubereats://` M ·
Deliveroo `deliveroo://` M · Instacart ? · Just Eat ?

**Browsing & lurking** — Zillow `zillow://` M · Redfin `redfin://` M ·
Rightmove ? · Autotrader ?

#### The device run, complete (2026-08-05)

221 apps, every one opened on a real iPhone. **144 verified, 77 not** — and
the confidence tiers turned out to mean something:

| Tier | n | Opened | |
|---|---|---|---|
| already shipping | 32 | 29 | **90%** |
| confirmed from a source | 27 | 24 | 88% |
| plausible | 36 | 30 | 83% |
| name-guess | 126 | 61 | **48%** |

The guess tier is a coin flip, which is the whole argument for the run: half
of those would have shipped as dead buttons.

**Three of the thirty-three schemes already in production are dead.** Apple
News, Temu and Shein. Nobody changed them; the apps did, and there was no
mechanism that would ever have told us. That is what a catalog with no
verification dates looks like after a year, and it is why `Entry.verifiedOn`
now exists: "we checked" is worthless without "when".

**Nothing ships schemeless (Ananta, 2026-08-05).** The 77 unconfirmed apps
became a commented wishlist inside `SchemeRegistry`, each with the candidate
that was tried and failed so nobody spends the same guess twice. The reasoning
is that a catalog entry is a promise that tapping "Open" opens something, and
an entry with no scheme quietly is not — better an app you cannot yet track
than a button that does nothing. Promoting one is a three-line change: find the
real scheme, confirm it on device, move the line up with a date on it.

The vocabularies shrank with it, to 144 codes plus `other`. That is not
cosmetic: a code for an off-catalog app cannot be emitted by a tracked target,
but it *can* be emitted by a grandfathered one sharing the name — and if the
name is a news or dating app that bypasses bucketing entirely, since bucketing
keys off a category an off-catalog app does not have. The bucketing test caught
exactly this with Newsmax.

Whole categories came back empty, which is information rather than failure.
Every gambling app except Sleeper, Polymarket and Kalshi. Most of the AI apps
except ChatGPT, Claude and DeepSeek. Most partisan news. Those are apps whose
schemes are genuinely private, and they ship schemeless: they track, chart and
review exactly like the rest, and only the "Open" shortcut is missing.

#### What the lookup pass found (2026-08-03)

The community sources were pulled and cross-checked: the gadgethacks list (via
the roachhd gist, 1.5k lines), davidblue's mirror of it, the url-schemes-store
repo, and ThirdPartyMailer's client table. Targeted searches followed for the
categories the lists don't cover. Results:

**Confirmed from sources (upgraded to H):**

| App | Scheme | Note |
|---|---|---|
| Gmail | `googlegmail://` | |
| Outlook | `ms-outlook://` | |
| Spark | `readdle-spark://` | |
| Proton Mail | `protonmail://` | |
| Yahoo Mail | `ymail://` | |
| Fastmail | `fastmail://` | worth adding to Mail |
| Signal | `sgnl://` | |
| Telegram | `tg://` ✓, also `telegram://` | |
| Pocket | `pocket://` | |
| Vimeo | `vimeo://` | |
| Hulu | `hulu://` ✓ | re-confirmed |
| ESPN | `sportscenter://` | not `espn://` |
| Duolingo | `duolingo://` | |
| DoorDash | `doordash://` | |
| Strava | `strava://` | community-documented, incl. deep paths |
| Venmo | `venmo://` | reverse-engineered, widely used |
| PayPal | `paypal://` | |
| Cash App | `squarecash://` (also `cashme://`) | not `cashapp://` |
| Clash of Clans | `clashofclans://` | the one game the lists had |
| Words with Friends | `WordsWithFriends3://` | case-sensitive, versioned |
| Coinbase | `com.coinbase.consumer://` | not `coinbase://` |
| WeChat | `weixin://` | not `wechat://` |
| Viber | `viber://` | officially documented (developers.viber.com) |
| Teams | `msteams:` | officially documented (Microsoft Learn) |
| Walmart | `walmart://` | confirmed via URLgenius |
| RedNote | `xhsdiscover://` | **device-confirmed**, first result of the section-H run |

**Three of those are the cautionary tale in miniature:** `WordsWithFriends3`,
`com.coinbase.consumer`, and `squarecash` are what the guessable names are
actually not. Every one of them would have failed as a guess, which is the
whole argument for not shipping guesses.

**Confirmed absent from every public source:** the AI apps (ChatGPT was
searched directly, including its developer forum — OpenAI has published no
scheme), every gambling and prediction-market app, and effectively all games
beyond Clash of Clans. Zillow too. These are not obscure apps; their schemes
are simply not public. The lists cover the 2015–2021 era of documented apps,
and the newer or more locked-down half of this catalog post-dates that era.

A second pass (2026-08-03, same day) chased the sources AI search answers
appear to draw from: URLgenius's per-app marketing pages (no public per-app
index; their FAQ confirmed only `walmart://`), public code search over
committed `Info.plist`s (grep.app and searchcode are both bot-walled now), the
Chinese scheme communities (nothing current surfaced), and official developer
docs (which is where Viber and Teams above came from — the only two vendors in
the missing set that publish their schemes).

**Why AI search answers seem to "know" these schemes:** mostly they are
pattern-completing `appname://` from the same few public lists this pass
already mined. That guess is exactly what the confirmed misses disprove —
`WordsWithFriends3`, `com.coinbase.consumer`, `squarecash`, `weixin`,
`sportscenter` — so a confident AI answer for an undocumented app is a
candidate at best, and should go through the same device check as any other
guess.

**The remaining ~80 therefore need on-device discovery, not more searching.**
The reliable method, which fits the decision that every scheme is
hand-confirmed anyway: obtain the IPA via Apple Configurator, unzip it, and
read `CFBundleURLSchemes` out of the app's `Info.plist` — that is the app
declaring its own schemes, no guessing anywhere. Then confirm the scheme opens
the app. Tedious, roughly a minute or two per app, and it produces exactly one
tier: verified.

#### Roughly where that leaves us

| Tier | Count | What to do |
|---|---|---|
| ✓ shipping | 33 | Re-check opportunistically |
| H (confirmed from sources) | ~25 | Confirm once on device |
| M | ~50 | Confirm on device; expect most to hold |
| ? | ~85 | **IPA inspection** — searching is exhausted |

The three shortening options stand, sharpened by the findings: ship the
✓/H/M ~110 as wave one (a tripled catalog, near-term); work the `?` tail by
IPA inspection as wave two; and any entry whose scheme resists discovery ships
without one — it tracks, charts, and reviews, minus only the Open shortcut.

### H. The pre-merge scheme test (Ananta's device pass)

Every scheme — ✓, H, M, and a best-guess for every `?` — gets opened on a real
iPhone before the catalog merges. Guesses are allowed **in the testbed**
precisely because the testbed is where guesses go to die; the no-guessing rule
applies to what ships, not to what gets tested.

#### The testbed page

Hand-typing 200 schemes into Safari is not a plan. Instead,
[`scripts/scheme-testbed.py`](../../scripts/scheme-testbed.py) (**written**;
zero-dep, `python3 scripts/scheme-testbed.py > testbed.html`) emits **one
self-contained 62KB HTML page** with a tappable row per app, grouped by
category: 191 rows, 32 shipping / 26 confirmed / 37 plausible / 96 guesses,
each row labelled with its tier so the tester knows how much to trust it before
tapping. AirDrop it to the phone or serve it from the Mac
(`python3 -m http.server`) and walk the list.

The page can even score itself. When a scheme opens an app, Safari backgrounds
the page, so `visibilitychange` fires; if the page is still visible ~1.5s
after a tap, the scheme failed. Each row records ✅/❌ automatically into
`localStorage`, and an "Export results" button copies the whole run as text to
paste back into this doc. (If the auto-detect proves flaky, the fallback is the
same page with a manual ✅/❌ toggle per row — the export button is the part
that matters.)

```mermaid
flowchart LR
    REG["Candidate table<br/>(G above, ? filled with guesses)"] --> GEN["scheme-testbed.py"]
    GEN --> HTML["one HTML page"]
    HTML -->|AirDrop| PHONE["iPhone Safari"]
    PHONE --> TAP["Tap each row"]
    TAP --> EXPORT["Export results -> paste back"]
    EXPORT --> FOLD["Fold into SchemeRegistry:<br/>OPENED ships, FAILED to IPA pile"]
```

#### The protocol, per app

1. **Is the app installed?** If not, the tap proves nothing — "not installed"
   and "wrong scheme" fail identically (no App Store fallback exists for
   schemes). Either install it first (free apps: get, test, delete) or mark the
   row **SKIPPED** and leave it for the IPA route.
2. **Tap the row.** Opens the app → **OPENED**. Safari's "address is invalid"
   error with the app installed → **FAILED**, the guess is wrong.
3. Move on. One pass, no debugging mid-run; failures get investigated later.

#### Result vocabulary (what gets pasted back)

| Mark | Meaning | What happens to the entry |
|---|---|---|
| **OPENED** | App installed, scheme launched it | Ships with the scheme |
| **FAILED** | App installed, scheme errored | Guess is dead: GitHub code search, then IPA inspection |
| **SKIPPED** | App not installed | IPA inspection on the Mac (no phone install needed) |

The paste-back format is one line per app, `Name: MARK`, in any order. Results
get folded into the worklist in section G, sources noted, and only OPENED
entries ship with a scheme — a FAILED or SKIPPED app can still ship, just
linkless until its scheme is found.

#### The testbed becomes a standing tool

Reversed (Ananta, 2026-08-05). It was going to be deleted after the run, on the
reasoning that its only output was the results table. That was wrong in a way
the run itself demonstrated: **three of the schemes shipping before this work
had already died**, and nothing would ever have told us. Checking schemes is not
a one-off, it is a chore with no natural trigger, and a chore with no tool
does not get done.

So it lives at [`scripts/check-schemes.py`](../../scripts/check-schemes.py) and
reads `SchemeRegistry.swift` rather than carrying its own copy of the catalog —
it cannot drift from what ships. It renders two lists: everything shipping,
**sorted oldest-verification-first** because staleness is what you are hunting,
and everything on the wishlist with the candidate that failed. Its header
documents the whole loop, including the IPA route for apps that cannot be
tested by tapping.

#### Practicalities

- **Batch by category** and do gambling last: sportsbooks are region- and
  age-gated, several demand location permission at first launch, and a few
  will not even install outside their licensed states. Expect SKIPPEDs there.
- **Second tap on iMessage-style schemes:** `sms://` and friends open a
  compose surface rather than "the app"; OPENED still counts.
- **The ✓ tier is in the run too.** The 33 shipping schemes have never been
  systematically re-verified; this is the cheapest chance to catch drift.
- **Cooldown interference:** none — the testbed opens apps directly from
  Safari, no Attention Mirror involvement, so no reaches are logged and no
  automations fire beyond the user's own existing ones. (If an automation IS
  set up for a tapped app, the intercept will appear mid-test; that is the
  product working, not a test failure. Skip through it.)

### E. Categories to add

Current: social, video, messaging, news, shopping, dating, other (unused).

Proposed additions, each with a corpus-code decision attached:

| Category | ~Count | Corpus treatment |
|---|---|---|
| Games | 31 | Per-app codes — return-loop and session games both |
| Habit & streak | 5 | Per-app codes — Duolingo above all |
| Food delivery | 5 | Per-app codes |
| Browsing & lurking | 4 | Per-app codes |
| Mail | 6 | Per-app codes (Gmail, Outlook, Spark…) |
| AI & chat | 8 | Per-app codes (ChatGPT, Claude, Gemini, Grok, Perplexity, Copilot…) — a genuinely new behaviour worth studying |
| Gambling, betting & prediction markets | 13 | Per-app codes (DraftKings, FanDuel, Polymarket, Kalshi…) — see the note below |
| Adult | **0** | Not possible as apps — see the listing above; tracked sites already cover it, and are excluded from the corpus entirely |
| Finance & trading | 6 | Per-app codes — the "check the portfolio" reach is real |
| Sports scores | 5 | Per-app codes |

**On gambling:** added at Ananta's request, and it belongs — compulsive
reaching for a betting app is squarely what this product mirrors, and
prediction markets (Polymarket, Kalshi) belong with it for the same reason even
though they are regulated as derivatives rather than as gambling. Unlike adult
and dating, none of it is an Art. 9 special category, so the default is to
publish normally. Worth a moment's thought anyway, since "reaches for a
betting app 40 times a day" is sensitive in a different way (problem gambling)
even though the law does not classify it. Recommendation: publish normally,
revisit only if a specific finding looks like it identifies harm in a small
group — which the k-anonymity gate should already prevent.

**On AI:** the most interesting addition in the list, because it is the one
behaviour here with no established baseline. Reaching for ChatGPT compulsively
is new enough that nobody knows what normal looks like, which makes it the
category most worth having per-app resolution on.

Also: retire `.other` as a category, or give it entries. A dead case in a
`CaseIterable` that drives UI is a small trap.

## Recommendation

Ship the catalog growth as data, behind a failure hook and a search-first add
screen.

1. **Add the failure hook.** Capture `openURL`'s `accepted` Bool, record
   `FailureCode.targetOpenFailed` carrying the `AppCode`, surface it in
   Diagnostics, and show the user a plain message instead of dismissing.
2. **Rebuild `TrackedAppsView`** as search-first over `SchemeRegistry.grouped`,
   with tracked apps pinned to the top. Keep the existing SF Symbol rows.
3. **Add one `AppCode` case per new app**, bump the payload schema version, and
   migrate the server. No buckets.
4. **Grow `SchemeRegistry` to ~175–200 entries across ~11 categories**, every
   entry carrying a scheme confirmed by hand.
5. **Delete `LSApplicationQueriesSchemes`** from `project.yml`.
6. **Do not add a request surface.** 0059 declined it deliberately; a 200-app
   catalog weakens the case further.

Sequencing: **1 and 2 ship before 4.** The hook wants to exist before 200
unverified-in-the-wild schemes land, and the add screen is worth rebuilding at
33 apps.

```mermaid
flowchart LR
    P1["1. Failure hook<br/>FailureLog row"] --> P3["4. Catalog data<br/>~175-200 entries"]
    P2["2. Add screen<br/>search-first"] --> P3
    P0["3. One AppCode per app<br/>+ server migration"] --> P3
    P3 --> P4["Adult category<br/>(needs a policy call)"]
    P2 -.->|"independent"| P5["Delete dead<br/>LSApplicationQueriesSchemes"]
```

## Example Code

### An entry, and the codes that must follow it

```swift
struct Entry: Identifiable, Hashable {
    var id: String { name }
    let name: String

    /// The custom scheme, hand-confirmed before it ships. Undocumented and
    /// drift-prone by nature, so `FailureCode.targetOpenFailed` is how we hear
    /// about it when one dies rather than discovering it from a user.
    ///
    /// Universal links were considered and declined (0061): they only reach
    /// the app if it claims the domain AND the user has not already sent that
    /// domain to Safari, which is a preference we cannot read.
    let scheme: String

    /// Legacy. New entries use the monogram row instead (0060 AppRow).
    var symbol: String = "app.dashed"
    var category: Category = .other
}

Entry(name: "ChatGPT",      scheme: "chatgpt://",     category: .ai),
Entry(name: "Roblox",       scheme: "roblox://",      category: .games),
Entry(name: "OnlyFans",     scheme: "onlyfans://",    category: .adult),
```

Every one of those needs a matching `AppCode` case — one per app, no buckets —
or `testEveryTrackedAppInTheRegistryHasAnAppCode` fails, which is the point of
that test.

### The failure hook

```swift
// FailureLog.swift — one new code in the closed vocabulary.
/// A tracked app's scheme did not open anything (0061). Almost always a scheme
/// that drifted with an app update; occasionally an app the user uninstalled.
/// Carries the AppCode, because "a scheme died somewhere" cannot be repaired.
case targetOpenFailed = "target.open_failed"
```

```swift
// The message, where the action was. No em dashes, and it takes the blame.
if openFailed {
    Text("We couldn't open \(target.displayName). Your reflection is saved.")
        .font(.amBody)
        .foregroundStyle(Tokens.textSecondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .frame(minHeight: Tokens.primaryHeight)
}
```

```swift
/// Continue to the app. Deep-linking makes the OS re-fire the automation; the
/// armed re-trigger window swallows that echo (0044/0054).
private func openTarget() {
    guard !isDemo else { finish(); return }
    saveContent()
    RetriggerGuard.stamp(target.id)
    guard target.canDeepLink, let url = URL(string: target.urlScheme) else {
        finish(); return
    }
    openURL(url) { opened in
        // The Bool this used to discard. A dead scheme is now a ledger row
        // AND a sentence, instead of a button that silently does nothing.
        guard opened else {
            FailureLog.record(.targetOpenFailed,
                              app: AppCode(displayName: target.displayName))
            // Deliberately NOT finish(): dismissing after a failed open drops
            // the user somewhere with no explanation, which is the confusion
            // this is meant to fix. Stay put and say so.
            openFailed = true
            return
        }
        finish()
    }
}
```

### The sync test, unchanged

No amendment needed — with one code per app, the existing test is exactly the
guard we want, and every catalog PR that forgets a code fails loudly:

```swift
func testEveryTrackedAppInTheRegistryHasAnAppCode() {
    let missing = SchemeRegistry.known
        .map(\.name)
        .filter { AppCode(displayName: $0) == .other }
    XCTAssertTrue(missing.isEmpty,
                  "SchemeRegistry apps with no AppCode case: \(missing)")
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

### The adult category — decided, with consequences to carry

**Decided (Ananta, this pass): the category ships, treated exactly as the
dating codes are today.** Collected per app, withheld at publish, no
client-side gate, no new machinery. It covers both pornography apps and
adjacent creator platforms — OnlyFans and similar, which are not pornography as
such but occupy the same reach.

The parity is the whole design: dating already proved the pattern, so this is
~15 more codes on the same `WHERE app_code NOT IN (...)` list rather than a
second privacy mechanism to keep in step with the first.

The consequences to carry deliberately rather than discover later:

- **Collected, never published.** `ResearchPayload.swift` already reasons that
  a published "people reach for `<dating app>` at 11pm" inference "borders an
  Art. 9 inference about sex life." For adult apps it does not border it. The
  existing mechanism handles this exactly: the server's publishable views
  withhold by code (`WHERE app_code NOT IN (...)`), with no client-side gate,
  because withholding is a publish-time policy. Every adult code joins that
  list on the day it is added — and it must be the same commit, or there is a
  window where a publish would include them.
- **Creator platforms are the harder call, not the easier one.** OnlyFans is
  not pornography by classification, which makes it tempting to treat as
  ordinary. But the *inference* from reaching for it is the same inference, and
  Art. 9 is about what can be concluded, not about how a store rates an app.
  Withhold them too.
- **The mirror shows app names on screen.** "You reached for `<title>` 14 times
  today" sits on the home screen. Privacy is flat since 0054 — one `AppLock`
  switch, no per-target sensitivity — and this doc does **not** reopen that.
  But shipping adult titles makes that flat model considerably more
  load-bearing, and it is now a knowingly re-affirmed decision rather than an
  inherited one.

### The Art. 9 reasoning, corrected — RESOLVED

Three passes of this doc leaned on Art. 9 to justify withholding dating, and
then news, from publication. Ananta pushed on it:

> I don't really get the Article 9 problem here with bucketing all dating app
> usage. Because this is for the corpus, right? So it's not even individual
> information?

**That is correct, and the earlier framing was wrong.** A contribution row
carries `week`, `appVersion`, `platform` and `receivedOn` — no identifier, no
IP, no join key — and a published view requires at least 50 distinct
contributions across at least 4 weeks. What comes out is aggregate statistics
about a population. Anonymous statistics are not personal data at all, so
Art. 9 has nothing to attach to: "people reach for dating apps at 11pm" is a
fact about attention, not a special-category inference about anyone.

The framing was inherited from 0052's comment, which was itself written about
publication, and repeated here without checking whether it survived
aggregation. It does not.

**Where the exposure actually is: collection.** The single weekly payload is
the only place the data is ever about one person, and a week of 220 apps × 24
hours is a reasonably distinctive pattern even without an identifier attached.
That is the layer worth protecting, and withholding at publish time does
nothing for it.

**So the design inverted (Ananta's proposal, implemented):** cells gain a
`category`, sent on every cell, and dating and news apps report their category
*and no app at all*. The specific app never leaves the phone. That is strictly
stronger than storing it and promising not to publish it, and it means both
categories can be published normally, keeping findings that would otherwise
have been discarded for a reason that did not hold.

Three things fall out of it:

- **The withheld-code list retires.** It was hand-maintained, had to be edited
  every time the catalog grew, and had already gone stale once when its
  migration was not registered in the drizzle journal.
- **k-anonymity improves for the long tail.** A category cell is fat where a
  per-app cell is thin, so "shopping at 11pm" clears the floor that forty
  individual retail apps never would.
- **The published slice caveat softens.** The methodology still notes that
  per-app findings are the popular head, but category findings now cover
  everything.

### Other open questions

- ~~**A biased published slice.**~~ **Resolved (2026-08-04):** accepted, and
  `docs/RESEARCH_METHODOLOGY.md` gains a sentence saying so. With per-app codes
  and no buckets, thin apps never clear the publication threshold, so what gets
  published is the popular head of the catalog rather than everything tracked.
  Saying it costs a line, and that document already states its own limits
  everywhere else — leaving this one unstated would be the out-of-character
  choice.
- **Scheme drift.** 33 schemes are already "worth re-verifying occasionally"
  and nobody does. Hand-verification fixes the ship-day state; only the failure
  ledger tells us about month six.
- **Community scheme lists are unlicensed, unversioned, and occasionally
  wrong.** Fine as the place candidates come from; the hand-check is what turns
  a candidate into something we are willing to ship.
- ~~**Who checks 200 schemes, and when do they check them again?**~~
  **Resolved (2026-08-04):** no new ritual. `target.open_failed` rides the
  operational stream it is already on and becomes a fifth row in the
  [weekly review runbook](../WEEKLY_REVIEW_RUNBOOK.md)'s "Is it working?"
  table, watched exactly like `review.week_abandoned` is.

  It stays at `.warning` severity, and that is the point: `reviewWeekAbandoned`
  is deliberately the only `.error` in the vocabulary because it is the only
  thing worth waking somebody for. A dead scheme is not an emergency — the app
  still intercepts, still records the reach, still charts it; only the shortcut
  out is missing. So it is a thing you notice on a Monday, not a page. If one
  app dominates the rows, that is the re-audit trigger.
- **Name collisions in search.** "Messenger" vs "Facebook Messenger", "X" vs
  literally any query containing x. Ranking needs a prefix-match bias, not a
  bare `contains`.
- **Grandfathered custom targets** still exist from pre-0059 builds and must
  keep working through all of this.

## Implementation Checklist

**Phase 0 — the failure hook (ships at 33 apps)**

- [x] Add `FailureCode.targetOpenFailed = "target.open_failed"` to the closed
      vocabulary, at `.warning` (NOT `.error` — a dead scheme is not a page)
- [x] Add its row to `docs/WEEKLY_REVIEW_RUNBOOK.md`'s "Is it working?" table
- [x] The row carries the `AppCode` (decided)
- [x] Capture `openURL`'s `accepted` Bool in `openTarget()`; record on false
- [x] On failure do NOT `finish()`: stay on screen, replace the action with the
      message, leave the mirror link and the close button as the ways out
- [x] Copy takes the blame ("We couldn't open X"), and carries no em dash
- [x] Same handling on the "Skip & Open" path, which shares `openTarget()`
- [x] Surface the code in `DiagnosticsView` alongside the existing ledger rows
- [x] Confirm the macOS path still compiles behind its `#if`

**Phase 1 — the add screen (ships at 33 apps, no catalog change)**

- [x] Rebuild `TrackedAppsView` on `ScrollView` + `Card` + `SectionLabel`,
      keeping the existing SF Symbol rows (iconography is design's, later)
- [x] Drive it from `SchemeRegistry.grouped` instead of a flat list
- [x] Add `.searchable` with prefix-biased ranking
- [x] Pin tracked apps to a "Tracked" section at the top
- [x] Snapshot goldens, light and dark, for empty/searching/results
- [x] Leave `AskAppView` alone — it lists tracked apps and does not grow
- [x] Delete `LSApplicationQueriesSchemes` from `project.yml`

**Phase 2 — the corpus**

- [x] Add one `AppCode` case per new app; no buckets
- [x] Bump the payload `schema` version
- [x] Server migration accepting the new codes
- [x] Add every adult and creator-platform code to the server's withheld list,
      **in the same commit that adds the codes**
- [x] Update all three privacy copies in lockstep: `site/src/pages/privacy.md` §3,
      the in-app research disclosure, and `docs/RESEARCH_METHODOLOGY.md`
- [x] Add the sentence to `docs/RESEARCH_METHODOLOGY.md`: the published slice
      is the popular head of the catalog, not everything tracked

**Phase 3 — the catalog data**

> Landed 2026-08-04 with the schemes **unverified**, at Ananta's call: the data
> ships now and the schemes are corrected from the device run before merge. The
> five unchecked boxes below are that run, and they are the merge gate. Nothing
> else in this doc is outstanding.

- [x] Add categories: games, mail, ai, finance, sports, gambling, adult
- [x] Write `scripts/scheme-testbed.py` and generate the testbed page from the
      candidate table, `?` rows filled with name-guesses (test-only)
- [x] Ananta's device pass per section H — 221 apps, 144 verified
- [x] FAILED rows: moved to the wishlist comment with the candidate that failed
- [x] Assemble remaining candidates from the community lists
- [x] **Every shipped scheme is OPENED in the section-H run** — FAILED and
      SKIPPED entries ship linkless or wait
- [x] Add ~150 non-game entries and ~25 game entries
- [x] Retire or populate `Category.other`
- [x] Update `SchemeRegistry`'s doc comment: schemes are verified at ship time,
      and `target.open_failed` is how we hear about drift after
- [x] `scripts/scheme-testbed.py` becomes `scripts/check-schemes.py`, a standing
      tool that reads the shipped catalog — kept, not deleted (2026-08-05)

**Phase 4 — adult, which is a copy task not a code one**

- [x] Decide whether onboarding or the Safari-setup screen mentions that any
      site can be tracked, adult ones included — **decided: no new copy.**
      `TrackedSitesView` already takes any domain and says so, and singling out
      adult sites in onboarding would make the app's least-private-feeling
      moment out of a feature whose whole privacy story is that web reaches
      never leave the device. It stays discoverable rather than advertised.
- [x] No catalog entries, no codes, no withhold-list changes: web reaches never
      reach the corpus

## Validation Checklist

- [x] A tracked app with a working scheme opens, and logs nothing
      (2026-08-06, plus Grok over a universal link)
- [x] A tracked app with a deliberately broken scheme: the intercept STAYS
      OPEN, shows "We couldn't open X", the reach is still recorded, the words
      are still saved, and exactly one `target.open_failed` row appears
      (2026-08-06, via a temporary bogus scheme on Reddit)
- [x] The same from "Skip & Open", where there is no confirmation screen behind
      (2026-08-06 — this check caught a real bug: the failure note only
      rendered on the confirmation screen, so a skip-tap on a dead scheme
      visibly did nothing. A failed open now routes to the confirmation.)
- [x] That row names the app (if the `AppCode` decision was yes) and carries
      no free-form string
- [x] `grep -rn "canOpenURL" AttentionMirror/` stays empty after the
      `LSApplicationQueriesSchemes` deletion
- [x] `testEveryTrackedAppInTheRegistryHasAnAppCode` passes with every new app
- [x] No adult or creator-platform code appears in any publishable view
- [x] Search finds "Roblox" from "rob", and "Messenger" ranks above "Facebook"
      for the query "mess"
- [x] `AskAppView` is unchanged and still lists only tracked apps
- [x] Device test: the add screen at 200 entries scrolls at 60fps and
      Dynamic Type XXL does not clip a row
      (scrolling verified on device 2026-08-05; the Dynamic Type XXL pass is
      DEFERRED to the pre-launch checklist — Ananta, 2026-08-06)
- [x] Grandfathered pre-0059 custom targets still track and still collapse to
      `.other`

## References

- [0059 — Catalog Only App Tracking](0059_[_]_CATALOG_ONLY_APP_TRACKING.md) — set the ceiling this doc raises
- [0060 — One Surface: A Design System And Dark Mode](0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md) — `AppRow`, `Card`, `SectionLabel`
- [0052 — the corpus and its two-party schema decisions](.) — precedent for syncing wire changes with Chris
- [`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift), [`ResearchPayload.swift`](../../AttentionMirror/Core/ResearchPayload.swift), [`TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift), [`ReflectionContainer.swift`](../../AttentionMirror/Reflection/ReflectionContainer.swift)
- [`docs/RESEARCH_METHODOLOGY.md`](../RESEARCH_METHODOLOGY.md) — the Art. 9 reasoning this doc extends to adult apps
- Apple: [`LSApplicationQueriesSchemes` limits](https://developer.apple.com/forums/thread/4650) · [canOpenURL changes in iOS 9](https://cromulentlabs.wordpress.com/2016/01/15/explanation-of-canopenurl-changes-in-ios-9/) · [Querying URL schemes](https://useyourloaf.com/blog/querying-url-schemes-with-canopenurl/)
- Screen Time APIs: [developer's guide](https://medium.com/@juliusbrussee/a-developers-guide-to-apple-s-screen-time-apis-familycontrols-managedsettings-deviceactivity-e660147367d7) · [monitoring app usage](https://crunchybagel.com/monitoring-app-usage-using-the-screen-time-api/) · [getting the entitlement](https://newly.app/how-to/family-controls-entitlement)

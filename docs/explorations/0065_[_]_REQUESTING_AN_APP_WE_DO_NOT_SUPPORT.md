# Requesting An App We Do Not Support

> **Written against a pre-0061 tree, renumbered twice.** This doc was drafted while 0061
> ("Raising The Catalog Ceiling") was still unmerged, so its original numbers
> and file references described a 33-app catalog and the old `TrackedAppsView`.
> Corrected below after merging `main`. The design is unchanged; what changed is
> the size of the problem it solves and one explicit disagreement — see
> "Reconciling with 0061". It was 0061, then 0062, and is now 0065: main landed a paid loop, a cron exploration, a delivery ledger and an icons decision while this branch was in review. The icons doc concluded *against* real app icons, so the picker rows it touches are unchanged here.

## Problem Statement

Since [0059](0059_%5B_%5D_CATALOG_ONLY_APP_TRACKING.md) the shipped catalog is the
ceiling: the custom-app form is deleted, and an app not in
[`SchemeRegistry.known`](../../AttentionMirror/Core/SchemeRegistry.swift) cannot
be tracked at all. [0061](0061_%5Bx%5D_RAISING_THE_CATALOG_CEILING.md) raised
that ceiling hard — **145 entries across 16 categories**, up from 33 across 6,
every scheme hand-verified with a date, plus a
[`check-schemes.py`](../../scripts/check-schemes.py) audit tool and a wishlist of
roughly 75 apps whose schemes nobody has confirmed yet. It also rebuilt the add
screen as search-first and renamed it "Add a mirror".

0059 chose the ceiling to be *silent*, and left a tombstone comment saying so:

> a request row (GitHub issue, mailto, site form) was weighed and declined,
> since each buys a thin signal for a permanent surface and, in two cases, an
> amendment to the published Contact copy. A more comprehensive answer comes
> later.

(That comment lived in `TrackedAppsView`; 0061's rebuild of the file removed it.
The sibling comment in
[`OnboardingFlow.swift:190`](../../AttentionMirror/Onboarding/OnboardingFlow.swift:190)
survives.)

Later is now. Ananta:

> I would like to add the ability to allow a user to request apps that aren't yet
> supported by Attention Mirror. I think this would basically be a button, and a
> form field, that emails us or somehow notifies us?

So this doc reverses 0059's declination on purpose. What it must not do is
reverse it *carelessly*: the two costs 0059 named are still real, and one of them
is bigger than 0059 realised. A free-text field that reaches our server is the
first time the app transmits words the user typed to **us**, and
[`privacy.md`](../../site/src/pages/privacy.md:191) currently promises the
opposite in bold, under a heading that counts to three:

> **And we never receive the words you write or speak in the app** — not on our
> server, not in any log.

## Reconciling with 0061

0061 is merged and checked off, and its sixth recommendation is the opposite of
this doc:

> **Do not add a request surface.** 0059 declined it deliberately; a 200-app
> catalog weakens the case further.

That is a fair argument and it is now partly borne out: at 33 apps the ceiling
bound constantly, at 145 it binds rarely. It is not, however, the last word,
because Ananta asked for this surface **after** 0061 shipped. The instruction
supersedes; what is worth carrying forward is the amendment 0061's numbers make
to *why* we are building it.

**The case changes shape rather than disappearing.** At 33 apps the request
field was a pressure valve on a ceiling most users would hit. At 145 it is
closer to a **prioritisation instrument**, and there is now a concrete queue for
it to prioritise: the ~75-app wishlist inside `SchemeRegistry`, each entry
blocked on someone finding and confirming a URL scheme by hand. A request that
names a wishlist app is a direct signal about which scheme hunt is worth an
afternoon. That is a better justification than the one this doc was drafted with,
and it is the one to put in the code comment.

**What that means for scale.** Every volume assumption here should be read
downward: fewer requests, a longer tail, more of them for apps that are
genuinely obscure. The 5-per-hour rate limit is unaffected. The "does a webhook
scale as a triage inbox" worry mostly evaporates. The argument against an email
field gets stronger, not weaker — a mailing list is even less justifiable at low
volume.

**What does not change.** Every privacy and copy consequence in this doc is
volume-independent: the fourth stream in `privacy.md`, the narrowed "words you
write" sentence, the one-field rule, the redaction. Those cost the same at ten
requests a month as at a thousand.

## Executive Summary

| | |
|---|---|
| **The ask** | A button and a field, in the app, that tells us which app is missing |
| **Already built** | The notification channel. [`alert()`](../../server/src/index.ts:56) POSTs to `ALERT_WEBHOOK` today; "notifies us" costs one call |
| **Already built** | The whole transport shape. [`ResearchContribution.post`](../../AttentionMirror/Core/ResearchContribution.swift:107) is an unauthenticated, header-free POST to a Railway desk with a rate limiter and a zod-validated body. Copy it |
| **The real cost** | Copy, not code. `privacy.md` gains a fourth thing the app can send, and its "we never receive the words you write" sentence has to be narrowed to reflections |
| **The trap** | An optional email field. Apple says a free-form field needs no privacy label, but a field you *ask* to hold an email does. One text field, no email, is the difference between zero label changes and two |
| **The other half** | A request we cannot fulfil for months is a worse experience than a silent ceiling. The supply side matters as much as the signal, and 0061 has just done most of it |
| **Good news on supply** | The app calls `openURL` and **never** `canOpenURL` — verified, zero hits, and 0061 deleted `LSApplicationQueriesSchemes` on the strength of it. A remotely-fetched catalog is technically open to us |
| **Recommended** | A request button at the bottom of every list in `TrackedAppsView` (search results and full browse), pre-filled from the query when there is one → one capped name field → `POST /v1/app-request` on the production desk → webhook alert. No email, no reply promise, no third party |

Not recommended: `mailto:` (publishes an address, dies on devices with no mail
account, gives us unstructured text), a hosted board (Canny/Featurebase at
$29/seat/month, a third party between the user and us), or `MFMailComposeViewController`
(Apple Mail only since iOS 14's default-mail-app setting).

## Current State In The Repository

### The dead end, exactly as it stands

```mermaid
flowchart TD
    U([User wants app X]) --> TAV["TrackedAppsView<br/>Settings → Add a mirror"]
    TAV --> R{"X in SchemeRegistry.known?"}
    R -->|"yes, 1 of 145"| OPEN["open(row) → AppSetupView"]
    OPEN --> DONE([Tracked])
    R -->|"no"| NOTHING["nothing"]
    NOTHING --> X([User leaves, we learn nothing])

    style NOTHING fill:#432,color:#fff
    style X fill:#533,color:#fff
```

0061 rebuilt that screen as search-first, which changes where this feature belongs.
The user who is about to hit the ceiling now does so **in the search field**:
they type an app name and get nothing they meant. The bottom of that result list,
not a row parked under 145 browse rows, is where the ceiling is discovered —
and the search field has the app's name already in hand, which the placement this
doc originally assumed did not.

### What already exists that this can reuse

**A one-way egress path with no identity.**
[`ResearchContribution`](../../AttentionMirror/Core/ResearchContribution.swift)
is the template in full: an `Info.plist`-overridable base URL
([:34](../../AttentionMirror/Core/ResearchContribution.swift:34)), a POST with
"no `Authorization`, no cookie, no custom header that could become an identifier
by accident" ([:107](../../AttentionMirror/Core/ResearchContribution.swift:107)),
and a `UserDefaults` latch so the same thing is never sent twice
([:24](../../AttentionMirror/Core/ResearchContribution.swift:24)).

**A server that already refuses, counts, and shouts.**
[`index.ts`](../../server/src/index.ts) has the three pieces a new ingest route
needs and none of them need writing:

- [`makeRateLimiter`](../../server/src/ratelimit.ts) — fixed window, IP hashed
  with a per-boot salt, never logged, never persisted.
- [`alert()`](../../server/src/index.ts:56) — a POST to `ALERT_WEBHOOK` with a
  `content` field, i.e. a Discord/Slack webhook. **This is the "notifies us"
  half of the ask, already shipped and already in production use** for issuance
  velocity and workspace mismatches.
- The `/v1/contribute` handler's discipline, which is the model to copy
  verbatim: cap the body before parsing, `strict()` zod, and log *paths* on a
  parse failure, never values ([:243](../../server/src/index.ts:243)).

**A redaction list that is asserted on.**
[`REDACT_PATHS`](../../server/src/log.ts:7) is exported specifically so a test
can prove redaction bites. A request's text field belongs on it.

**A GitHub issue path that deliberately transmits nothing.**
[`BugReport.issueURL`](../../AttentionMirror/Help/BugReport.swift:26) composes a
prefilled issue that the user submits themselves, in their own browser. Its doc
comment is the clearest statement of the property this feature is about to
spend:

> **Nothing is transmitted by the app.** We compose a URL; the user reads the
> fully-rendered issue in their own browser, on their own account, and presses
> submit themselves.

**A share extension that already accepts a web URL.**
[`ShareViewController`](../../AttentionMirrorShare/ShareViewController.swift)
activates on `NSExtensionActivationSupportsWebURLWithMaxCount: 1`
([project.yml:225](../../project.yml:225)). An App Store link *is* a web URL, so
sharing an app from the App Store into Attention Mirror today lands in the
tracked-**sites** flow and offers to intercept `apps.apple.com`. That is a
latent mismatch worth fixing on its own, unrelated to this feature.

### The copy that constrains this

Three published documents describe what leaves the device, and two of them would
become false:

| File | The sentence | What breaks |
|---|---|---|
| [`privacy.md:27`](../../site/src/pages/privacy.md:27) | "## The three things the app can send" | Becomes four |
| [`privacy.md:191`](../../site/src/pages/privacy.md:191) | "we never receive the words you write or speak in the app" | Must narrow to *reflections and journal entries* |
| [`privacy.md:203`](../../site/src/pages/privacy.md:203), [`terms.md:44`](../../site/src/pages/terms.md:44) | "Open an issue at github.com/…" | Only if we publish an email address. Under the recommendation, unchanged |

Note the asymmetry 0059 did not have in view: the *server* option leaves the
Contact copy alone (we publish no new address) but adds a fourth stream; the
*mailto* option leaves the streams alone but rewrites Contact in two documents.
Neither is free, and they are not free in the same place.

## External Research

**Apple's privacy label rules make one field a very different object from two.**
[App Privacy Details](https://developer.apple.com/app-store/app-privacy-details/)
carves out an explicit exemption:

> Examples of data that may not need to be disclosed include data collected in
> optional feedback forms or customer service requests that are unrelated to the
> primary purpose of the app and meet the other criteria above.

The other criteria are: not used for tracking, not used for advertising, the
collection is infrequent and optional and not part of primary functionality, and
the user affirmatively chooses to provide it each time. A one-shot "Request an
app" sheet meets all four. The same page then draws the line this design has to
respect:

> You're not responsible for disclosing all possible data that users may manually
> enter in the app through free-form fields … However, if you ask a user to input
> a specific data type into a text field, such as their name or email … then
> you'll need to disclose the specific type of data.

So: **a free-form "which app?" field needs no label entry; an "your email
(optional)" field adds Contact Info to the label.** That single decision is worth
more than any other in this doc.

**Guideline 1.2 (user-generated content) does not apply**, and it is worth
saying why rather than hoping. The
[review guidelines](https://developer.apple.com/app-store/review/guidelines/)
require filtering, reporting, blocking and published contact information for
apps where users post content — content that other users see. A request that
travels device → our database → our eyes and is never rendered back to any user
is not UGC in that sense. Nothing here creates a feed.

**Email from an iOS app is a worse channel than it looks.**
`MFMailComposeViewController`
[only composes through Apple Mail](https://developer.apple.com/documentation/messageui/mfmailcomposeviewcontroller),
which since iOS 14 may not be the user's default mail app and may not be
installed at all; `canSendMail()` returning `false` is a common, undiagnosable
dead end. A `mailto:` URL routes to whatever the user actually uses, which is
strictly better — but still fails silently on a device with no mail account
configured, and hands us a free-text email thread rather than a structured row.

**The market's answer is a public board, and it is not obviously the right one
at this size.** Opal runs a Discourse community with a "Feature Requests"
category; the tooling category (Canny, Featurebase) starts around
[$29/seat/month](https://quackback.io/blog/feedback-tool-pricing-comparison)
with the useful tiers far above that, and the open-source option
([Fider](https://fider.io), Go + Postgres, Docker) is free to run but is another
service to host, patch and moderate. All of them are public by default, which
turns "which apps are missing" into a signal we cannot read without also running
a comment section.

**one sec is the closest analogue and it confirms the supply problem.** 0059
already recorded that it ships a custom-app form and needs
[a second support article](https://tutorials.one-sec.app/en/articles/3378626)
for apps with no URL scheme, whose workaround is a one-action Shortcut. That is
the shape of the requests we are about to start receiving: some fraction of them
will be apps with no usable scheme, and the honest answer to those is not "soon".

## Key Findings

**1. The notification channel is already deployed.** `ALERT_WEBHOOK` is an
existing, configured environment variable that `alert()` posts to. A new request
route reaches us the same way issuance alerts do, with no mailbox, no SMTP
credential, no transactional-email vendor, and no new secret. "Emails us or
somehow notifies us" resolves to `somehow`, and `somehow` is one line.

**2. One field is exempt from the privacy label; two are not.** See External
Research. The design consequence is blunt: **no email field, no name field, no
"anything else you want to tell us" field.** One capped text field holding an app
name. Adding a reply channel later is a deliberate, labelled act.

**3. The app has never sent us words, and this ends that.** Not the app's first
egress — reflections already go to OpenRouter for the weekly review, disclosed in
`privacy.md`. But it is the first time free text goes to *our* server, which is
the specific thing the bold sentence at `privacy.md:191` promises. The promise
survives if it is narrowed to what it was always about (reflections, journal,
transcripts), and the request is disclosed as its own stream. It does not survive
being quietly left as-is.

**4. The corpus's "enforce it twice" principle transfers directly.**
[`corpus.ts`](../../server/src/corpus.ts:12) puts the closed vocabularies in
database CHECK constraints, not only in the client, because "a privacy property
worth having is a privacy property worth enforcing twice." For a free-text field
the analogue is a length cap and a charset constraint in SQL as well as in the
client: an app name needs letters, digits, spaces and a handful of punctuation,
and nothing else. That constraint is what stops an unauthenticated free-text
endpoint from becoming a place to store arbitrary content.

**5. Nothing declaration-shaped gates the catalog.** `grep` for `canOpenURL`
across the Swift sources returns **zero hits** — the app only ever calls
`openURL` to deep-link back, and `openURL` requires no declaration. 0061 reached
the same conclusion and acted on it, deleting `LSApplicationQueriesSchemes` from
`project.yml` outright. This matters because it means the supply-side fix (a
remote catalog) is technically available whenever we want it, and the only real
couplings are `AppCode` (a new app reports as `.other` until client and server
both ship its code) and SF Symbol availability — the latter now handled by
`SchemeRegistry.displaySymbol`'s fallback.

**6. Some requests are structurally unfulfillable.** An app with no working URL
scheme can be added to the catalog, but the return leg will silently no-op — the
exact failure 0059 called "our bug rather than the user's workaround." The
in-app copy must therefore promise that we *read* requests, never that we will
add the app.

**7. Tracked sites are an existing partial workaround.**
[`TrackedSitesView`](../../AttentionMirror/Targets/TrackedSitesView.swift) still
accepts an arbitrary domain. For a requested app with a real website, "you can
track the site today" is a true and useful thing to say in the same sheet, and
it costs one sentence.

**8. `AnalyticsEvent` can count this without naming it.** The enum is closed and
carries no associated values by design
([UsageAnalytics.swift:16](../../AttentionMirror/Core/UsageAnalytics.swift:16)).
A new `case appRequested = "app.requested"` gives the funnel number 0059's
"count the tap" option wanted, and now it is complementary to the name rather
than a substitute for it.

## Options And Tradeoffs

```mermaid
flowchart LR
    ASK([A button and a field]) --> A["A · GitHub issue<br/>prefilled URL"]
    ASK --> B["B · mailto:"]
    ASK --> C["C · POST to the desk"]
    ASK --> D["D · Hosted board"]
    ASK --> E["E · Share an App Store link"]

    A -.->|"account wall"| A2["bounces ordinary users"]
    B -.->|"publishes an address"| B2["Contact copy × 2, spam, silent failure"]
    C -.->|"fourth stream"| C2["privacy.md amendment"]
    D -.->|"$29/seat/mo or self-host"| D2["third party, public board"]
    E -.->|"no typing at all"| E2["exact identity, more taps"]

    style C fill:#2a4,color:#fff
```

| | Option | Build cost | What we learn | What it costs us elsewhere |
|---|---|---|---|---|
| **A** | Prefilled GitHub issue, like `BugReport` | ~2 h | The app name, from technical users only | Nothing. The app still transmits nothing |
| **B** | `mailto:` with prefilled subject | ~2 h | Unstructured text, from users with mail configured | An address in `privacy.md` + `terms.md`; spam; silent failure with no mail account |
| **C** | `POST /v1/app-request` on the desk + webhook alert | ~1–2 d | A structured row, from everyone | A fourth stream in `privacy.md`; an unauthenticated free-text endpoint to defend |
| **D** | Canny / Featurebase / self-hosted Fider | ~1 d + $ or ops | Names, votes, and a public board | A third party between user and us; moderation; monthly cost |
| **E** | Share an App Store link into the app | ~1 d | An exact App Store id, zero free text | A branch in the share extension; more taps; App Store detour |

**A is the cheapest and 0059 already rejected it for the right reason.**
`github.com/…/issues/new?…` renders a prefilled form only for signed-in
visitors. That gate is defensible for "Report a problem", whose users skew
technical; it is not defensible for "please add Duolingo", where the requester is
an ordinary user who bounces — costing us exactly the signal the feature exists
to collect. Nothing has changed since 0059 wrote that.

**B is the literal reading of the ask and the worst of the five.** It publishes
an address (permanently, in two legal documents), it produces free-text email
that nobody triages, it fails silently on a device with no mail account, and it
still needs an inbox that someone reads. Its one virtue — the app transmits
nothing — is real and is the reason it is not last.

**C is the recommendation.** Every piece exists: the transport shape, the rate
limiter, the alert webhook, the Postgres, the CI. What it costs is honesty work:
a fourth entry in the "things the app can send" list and the narrowing of one
bold sentence. That work is a feature, not a tax — it forces the design to stay
one field wide, because every field added has to be written down.

**D solves a problem we do not have.** A public board is for prioritising among
many requests from many users with votes. We have a 33-app catalog and no
launch. It also inverts the privacy posture: the request the user types would be
visible to everyone, hosted by someone else.

**E, and every other scheme for getting a more precise answer than a typed name,
is declined — not deferred.** The family includes sharing an app's App Store
page into our existing share extension (which yields an exact App Store id) and
an in-app picker over Apple's iTunes Search API (which yields `trackId` and
`bundleId`). Both remove ambiguity, both cost real friction, and the second is
an affiliate-programme API with no compatibility promise. Ananta, this pass:

> I just want the text field, and we will figure it out if there's a typo. We
> will search for the url scheme so they don't have to.

That is the correct call and it is worth stating why, because the reasoning is
not "later". A typo or an ambiguous name costs *us* thirty seconds of judgement,
once, on a request we were going to hand-verify anyway — we already have to find
and test the URL scheme on a device before the app can join the catalog. Paying
for machine-precision at the user's end, in taps or in a third-party dependency,
buys nothing the human step does not already cover. The asymmetry only inverts
at a volume of requests we do not have and may never have.

One finding survives the decline, because it is a bug rather than an option: the
share extension activates on any web URL
([project.yml:225](../../project.yml:225)), so sharing an App Store page to
Attention Mirror today offers to track `apps.apple.com` as a *site*. Unrelated
to this feature and worth fixing on its own.

## Recommendation

**Ship Option C, one field wide, with the copy amendment in the same PR.**

```mermaid
sequenceDiagram
    autonumber
    participant U as User
    participant App as Attention Mirror
    participant Desk as Desk (Railway)
    participant DB as Postgres
    participant Hook as ALERT_WEBHOOK
    participant Me as Maintainer

    U->>App: Settings → Add a mirror → "Request an app"
    App->>U: Sheet: one field, 64 chars, no email
    U->>App: "Duolingo" → Send
    App->>Desk: POST /v1/app-request {name, platform, appVersion}
    Desk->>Desk: rate limit · length + charset check · zod strict
    Desk->>DB: insert app_requests (name, received_on)
    Desk->>Hook: alert("app requested: Duolingo")
    Desk-->>App: 202
    App->>U: "Got it. We add apps in updates."
    App->>App: latch locally · UsageAnalytics.send(.appRequested)
    Hook-->>Me: notification
    Me->>Me: verify scheme on device
    Me->>App: SchemeRegistry.known += entry (next release)
```

The shape, stated as rules:

1. **The button lives at the bottom of the scroll, always** (Ananta, this pass).
   Not only in the empty state: at the end of *every* search result list, and at
   the end of the full browse list. One placement rule, no conditional
   affordance, and it reads the same whether the search found three apps or
   none — because "these three are not the one I meant" is just as common a
   dead end as zero results.

   When a search is active, **pre-fill the field from `query`** and label the
   button `Request "<query>"`, so the user confirms rather than retypes and we
   receive the name they actually searched for. With no search active it is a
   plain `Request an app` row and an empty field.

   Onboarding embeds the same view, so it comes along for free — which retires
   the separate "footer text under `PickAppStep`" plan and the worry about
   competing with that step's list.
2. **One field, and the user types a name into it.** Capped at 64 characters,
   trimmed, charset-limited. No email, no name, no free-form "anything else", and
   no scheme, id, bundle id or picker — **finding the URL scheme is our job, not
   theirs.** That is the same principle 0059 deleted the custom-app form for: the
   old form asked the user to know a scheme we could not validate for them. A
   request that asked for anything more precise than a name would be that mistake
   in a new costume. One field also keeps the App Store privacy label unchanged;
   see "The email question" below for what the one plausible second field costs.
3. **No reply promise.** The confirmation says we read every request and that new
   apps arrive in updates. It does not say "we'll add it", and it does not warn
   that some apps are unsupportable — that case is absorbed silently for now
   rather than spending a sentence of a three-sentence sheet on a caveat most
   requesters will never hit.
4. **No consent gate.** This is a user-initiated action, not passive collection,
   so it is not a `TelemetryConsent` stream and must not be gated on one. The
   *count* (`app.requested`) is gated on `.product` like every other event; the
   request itself is gated on the user tapping Send.
5. **A local latch**, like `contributedWeeksKey`: the same name is not sent
   twice, and the row shows what has already been asked for. The latch is also
   what makes the arrival notice below possible, so it is load-bearing twice.
6. **Never logged.** The name goes to the database and the webhook and nowhere
   else. `REDACT_PATHS` gains the field, and a test asserts it.
7. **Enforced twice.** Length and charset in the client *and* as SQL CHECK
   constraints, per `corpus.ts`'s precedent.

8. **The sheet says one thing.** No tracked-sites hint (declined by Ananta this
   pass — it was a true and useful sentence, and it was also a second subject in
   a sheet whose whole virtue is having one), and no caveat about apps we cannot
   support. Body, field, button.

**Which host.** The **production desk**
(`attention-mirror-production.up.railway.app`), not the corpus host. The earlier
lean was the corpus, on the grounds that anonymous traffic should sit away from
entitlement traffic — that is settled the other way now that the corpus is not
running at launch (Ananta, this pass). Pointing a launch feature at a service we
do not intend to operate would be a dead endpoint on day one. The desk is the
one that is up.

**Where the alert lands.** One `alert()` per accepted request, to the existing
`ALERT_WEBHOOK`, plus a `requestsToday` **count** in the daily summary. Note the
asymmetry, because it is easy to get backwards: the daily summary
([index.ts:284](../../server/src/index.ts:284)) is a `log.info` line, and names
must never reach a log — so the summary carries the number and the webhook
carries the names. That does mean user requests share a channel with issuance
alerts and workspace mismatches, which is the wrong long-term home for them.
Accepted for now, recorded as a `TODO` at the call site rather than solved: at
this volume the mixing is a mild annoyance, and the right fix (a second webhook,
or a daily digest POST that reads the day's rows back out of the table) is worth
choosing once we know the volume.

**Explicitly not in this pass:** an optional email field, a public board,
anything more precise than a typed name, macOS (`MacAppPicker` is a separate
product decision), and the remote catalog.

### Telling a requester their app arrived

The obvious way to close the loop is an email address, and it is not the best
way — see below for what it costs. There is a strictly cheaper one that the
design already pays for.

The local latch at `appRequest.sent` is a list of names **on the device that
asked**. When a later build ships that app, the app itself can notice:

```mermaid
sequenceDiagram
    participant U as User
    participant App as Attention Mirror (new build)
    participant D as UserDefaults

    Note over App: first launch after update
    App->>D: read appRequest.sent → ["Duolingo"]
    App->>App: match against SchemeRegistry.known
    App-->>U: "Duolingo is here. Tap to set it up."
    App->>D: drop the name from the latch
```

No email, no server call, no personal data, no sending domain, no unsubscribe,
no retention question — and it lands *in the app*, at the moment the user can
act on it, rather than in an inbox. It costs a fuzzy name match (case- and
whitespace-insensitive against `SchemeRegistry.known`, plus a small alias table
for "Twitter" → "X") and one banner.

Its one real limit: it only reaches devices that still have the app installed
and still hold the latch. A user who requested an app and then deleted Attention
Mirror is unreachable, and no channel short of email reaches them. That is the
whole case for the email field, and it is a narrower case than it first appears.

**Decided (Ananta, this pass):** build the arrival notice, not the email, and
treat the unreachable-lapsed-user as an accepted loss. **It ships in the first
PR**, on the home screen — an earlier draft scheduled it as a follow-up on the
grounds that it has no value until a granted request exists, and then the
confirmation copy went and promised it in so many words ("we will let you know
on the home screen"). A promise in the confirmation outranks a sequencing
preference. The email analysis below is kept as the record of what was declined
and what it would cost to change our minds.

### The email question

Ananta likes the optional email field. It changes five things, and they are worth
seeing together before deciding:

| | What changes |
|---|---|
| **App Store privacy label** | Gains **Contact Info → Email Address**. Apple is explicit: a free-form field needs no disclosure, but "if you ask a user to input a specific data type into a text field, such as their name or email … you'll need to disclose". An email is inherently identifying, so realistically it lands under **Data Linked to You** — a category the app currently has nothing in at all |
| **`privacy.md`** | Three separate places say "no name, no email" ([:34](../../site/src/pages/privacy.md:34), [:111](../../site/src/pages/privacy.md:111), [:134](../../site/src/pages/privacy.md:134)). They are each scoped to a specific stream, so none becomes *false*, but the page's overall claim gets materially weaker and the new section has to say so plainly |
| **Legal posture** | We would hold an identifier for the first time. That means a lawful basis (consent), a stated retention period, and a real deletion path — and, unlike the corpus, deletion is now *possible*, so it becomes obligatory rather than honestly impossible |
| **Infrastructure** | Sending the notification needs a transactional provider (Resend, Postmark), a sending domain with SPF/DKIM, and unsubscribe handling. The desk has none of that today, and none of it is a line of code |
| **Abuse surface** | An endpoint that accepts an address and later mails it is a way to make us send mail to a third party. Mitigable (one message ever, only about the requested app) but it is a new class of problem the current design does not have |

The honest summary: the email field is not one text field, it is a mailing list.
It is the correct answer if and only if reaching users who have since deleted the
app is worth a privacy-label category, a retention policy, and an email vendor.

**Decided:** ship without it, ship the arrival notice, and revisit with real
numbers — specifically, how many requests we get and how many are for apps that
take more than one release to land. If it goes in later, it goes in as a
deliberate, labelled act with all five rows above handled in the same PR, which
is exactly what a note in this doc is for.

### The supply half, and why it is a separate doc

A request signal we cannot act on faster than App Store review is a promise with
a two-week floor. Today that is acceptable: the app is pre-launch, "prototype
v0", and releases are frequent. It stops being acceptable at scale, and the fix
is already technically open to us because nothing calls `canOpenURL`:

```mermaid
flowchart TD
    REQ["app_requests table"] --> TRIAGE{"Maintainer triage"}
    TRIAGE -->|"scheme verified"| TODAY["Add to SchemeRegistry.known<br/>→ App Store release"]
    TRIAGE -->|"no usable scheme"| NO["Not fulfillable<br/>(one sec's problem too)"]
    TODAY --> SHIP([Ships in 1-2 weeks])

    TRIAGE -.->|"future"| REMOTE["GET /v1/catalog<br/>merged over the compiled list"]
    REMOTE -.-> FAST([Ships in a day])
    REMOTE -.-> CAVEAT["new apps report as .other<br/>until AppCode + corpus CHECK ship"]

    style REMOTE fill:#334,color:#fff
```

`/v1/config` already exists on the desk and already serves remote configuration
(`model`, `promptVersion`) — a `/v1/catalog` sibling is the same shape. Not now,
but the request row is what will make it worth building, so it is named here
rather than discovered later.

## Example Code

**The client.** One file, modelled on `ResearchContribution` down to the
base-URL override and the defaults latch.

```swift
// AttentionMirror/Help/AppRequest.swift

import Foundation

/// "Request an app" (0065) — the pressure valve on 0059's catalog ceiling.
///
/// The **only** thing the user types that reaches our server. Everything about
/// this type exists to keep that sentence true and narrow:
///
/// - One field. No email, no name, no free-form note. Apple's privacy-label
///   exemption for optional feedback forms holds for a free-form field and stops
///   holding the moment we *ask* for a specific data type like an email.
/// - Capped and charset-limited here, and again as a CHECK constraint in the
///   database. Same bet as the corpus vocabularies: worth enforcing twice.
/// - No identifier, no auth header, no retry queue. A dropped request is an
///   acceptable loss; a pseudonym is not.
enum AppRequest {
    /// Names already sent, so the same ask is never sent twice and the row can
    /// say so. On-device only; never transmitted.
    static let requestedKey = "appRequest.sent"

    static let maxLength = 64

    /// Letters, digits, spaces, and the punctuation that appears in real app
    /// names (`Disney+`, `X`, `Å`, `Yahoo! Finance`). Deliberately narrow: this
    /// is a name field, not a message box.
    static func normalize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...maxLength).contains(trimmed.count) else { return nil }
        let allowed = CharacterSet.alphanumerics
            .union(.whitespaces)
            .union(CharacterSet(charactersIn: "+.&'’!:-"))
        guard trimmed.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return trimmed
    }

    static func alreadySent(_ name: String, _ defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: requestedKey) ?? [])
            .contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Send one request. Returns the normalized name on success.
    @MainActor
    @discardableResult
    static func submit(_ raw: String,
                       defaults: UserDefaults = .standard,
                       send: (Body) async throws -> Void = Self.post) async -> String? {
        guard let name = normalize(raw), !alreadySent(name, defaults) else { return nil }
        let body = Body(name: name, platform: platform, appVersion: BugReport.version())
        do {
            try await send(body)
            var sent = defaults.stringArray(forKey: requestedKey) ?? []
            sent.append(name)
            defaults.set(Array(sent.suffix(50)), forKey: requestedKey)
            UsageAnalytics.shared.send(.appRequested)   // the count, never the name
            return name
        } catch {
            FailureLog.shared.record(.appRequestFailed,
                                     detail: (error as? ReviewError)?.telemetryCode ?? "transport")
            return nil
        }
    }

    struct Body: Encodable {
        let schema = 1
        let name: String
        let platform: String
        let appVersion: String
    }
    // …post() mirrors ResearchContribution.post: no Authorization, no cookie.
}
```

**The copy**, signed off by Ananta this pass. Every string, so the promises are
visible in one place:

| Where | String |
|---|---|
| Button, no search | `Request an app` |
| Button, after a search | `Request "<query>"` |
| Sheet body | `Tell us which app you'd like Attention Mirror to support.` |
| Field placeholder | `App name` |
| Unknown app | `Thank you for your request. We will let you know on the home screen when this app is available.` |
| On the wishlist | `<App> is on our wishlist too. We haven't found a working link for it yet. We'll let you know on the home screen if that changes.` |
| Already in the catalog | `Good news. That one's already in the app as <name>.` |
| Failed | `Couldn't send that. Try again.` |

**Three confirmations, not four.** An earlier draft had a fourth for the repeat
case ("You've already asked for this one"), then softened it, and Ananta's read
is that it should simply match the unknown-app line. Following that through
gives a better rule than a merged string:

> **What we say depends on the app. Whether we send depends on the latch.**

Those were always two concerns wearing one state. Resolve the message from
catalog → wishlist → generic, and let the latch decide only whether a POST goes
out. A repeat request for a wishlist app then gets the *wishlist* answer, which
is more useful than either version of the scolding line, and the sheet loses a
branch.

Nothing said this way is untrue. The user's request **is** on record, from the
first time; the home-screen promise still holds; the only thing not surfaced is
that this particular tap sent no packet, which is an implementation detail they
have no stake in. The latch still suppresses the duplicate, because the per-name
count is the prioritisation signal and one keen user tapping five times would
inflate it — that reasoning was never about the copy.

### The wishlist as data (Ananta, this pass)

The confirmation gets more specific by consulting what we already know about the
app, rather than by tracking anything about the request. 0061 left ~75 apps as a
commented wishlist inside `SchemeRegistry`, each with the candidate scheme that
was tried and failed. Promote that comment to a `wishlist: [Wish]` array (name,
category, tried scheme) and the sheet can answer properly.

**This is data, not rows.** The wishlist is never rendered in the catalog. 0061's
rule stands untouched: a catalog entry is a promise that tapping Open opens
something, and an entry with no scheme quietly is not. Nothing new appears in
`TrackedAppsView`; the wishlist is consulted at submit time and nowhere else.

Two independent decisions, which is why the diagram forks rather than chains:

```mermaid
flowchart TD
    S([User submits a name]) --> SAY{"What do we know<br/>about the app?"}
    S --> SEND{"In the local<br/>appRequest.sent latch?"}

    SAY -->|"in SchemeRegistry.known<br/>(often via an alias)"| B["'Already in the app as X'"]
    SAY -->|"on the wishlist"| D["'On our wishlist too,<br/>no working link yet'"]
    SAY -->|"neither"| E["'Thank you for your request'"]

    SEND -->|no| POST[["POST /v1/app-request<br/>+ latch the name"]]
    SEND -->|yes| SKIP["send nothing<br/>(the vote is already counted)"]

    style SKIP fill:#432,color:#fff
```

**A first-time request always sends, whatever branch the message took.** A
wishlist hit is the *most* valuable request we can receive, not a reason to
swallow one: it is a vote on a queue that already exists, and the count per name
is exactly the signal that decides which scheme hunt is worth an afternoon. The
body does not change and carries no "matched" flag — the name is enough, and the
server can group by it.

**One matcher, three callers.** Case- and whitespace-insensitive, punctuation
stripped. The catalog check, the wishlist check, and the arrival notice all want
the same function, so it is written and tested once.

### Aliases, which belong to the catalog rather than to this feature

The matcher above wanted a small "Twitter → X" table. That table is worth more
outside the sheet than inside it, so it goes on the data instead: `Entry` gains
`aliases: [String]`, and **search reads them** (Ananta, this pass).

Today searching "Twitter" returns nothing at all. The entry is named X, and
[`AppSearch.matches`](../../AttentionMirror/Targets/AppSearch.swift:31) tests the
display name and only the display name — so the app looks like it does not
support Twitter, which is the single most likely search a new user runs. Every
rename has this shape: Max was HBO Max, Threads' own scheme is `barcelona://`,
and plenty of people type "Insta" or "Snap" before they type the full name.

What changes in `AppSearch`, precisely:

- `matches` and `rank` take **searchable terms** (name plus aliases) rather than
  one name. A prefix hit on an alias should rank like a prefix hit on the name,
  or "twit" puts X below anything containing those letters.
- Browsing is untouched. `indexLetter` and the alphabetical sort keep reading
  the **name only**, so "Twitter" never mints a T section and X stays under X.
- A row matched by alias should say so: `X` with `Twitter` beneath it. Otherwise
  the user searches Twitter, sees a row called X, and cannot tell whether the
  app understood them.

Two consequences worth stating. First, this makes the "already in the catalog"
confirmation **rare**, since search will now find those apps directly — it stays
as a backstop for aliases nobody has listed yet, not as a main path. Second,
aliases are display and search only: `AppCode` keys off the entry, so the corpus
vocabulary is untouched and no server change is involved.

Wishlist entries carry aliases on the same field, for the same reason.

**Gotcha:** [`scripts/check-schemes.py`](../../scripts/check-schemes.py) parses
the wishlist out of the comment with a regex pinned to its exact shape
(`WANTED_RE`, `^    //   (\S.*?)\s+tried: (\S+)$`) and **exits with an error if
it parses zero entries**. Converting the comment to an array breaks the audit
tool unless the regex moves with it. That guard is why the breakage will be
loud rather than silent, but it still has to be handled in the same commit.

Two consequences of the copy, both load-bearing:

**The "sent" line is a promise, and it moves the arrival notice into this PR.**
It names a mechanism (the home screen) and a moment (when the app is available).
Shipping it without the notice built would be a straightforward lie to every
requester. The notice was scoped as a follow-up on the grounds that it has no
value until a granted request exists — true, but irrelevant next to a promise
already made in the confirmation. So it ships together, and specifically **on
the home screen**, because that is where the copy says to look.

**"We couldn't find a link" is sayable after all, because it is a fact about the
app rather than about the request.** The first pass declined it as a
*per-request status*: the design sends no identifier, so there is nothing to ask
the server about, and answering would need either a request id (an identifier we
refused) or a name-keyed `GET` that leaks which names we have declined. All true,
and all beside the point — the wishlist is a property of the **app**, it ships in
the binary, and consulting it costs no round trip and reveals nothing about who
asked. And since the message now depends only on the app, the repeat case needs
no line of its own at all — it inherits whichever of the three fits.

**The table.** Deliberately shaped like `contributions`: a `date`, not a
timestamp, and no column by which a row could be joined to anything else.

```mermaid
erDiagram
    APP_REQUESTS {
        serial id PK
        text name "<= 64 chars, charset CHECK"
        text platform "iOS | macOS"
        text app_version
        date received_on "date, not timestamp"
        text status "new | queued | shipped | declined"
    }
```

```ts
// server/src/requests.ts (0065)
export const appRequests = pgTable("app_requests", {
  id: serial("id").primaryKey(),
  name: text("name").notNull(),
  platform: text("platform").notNull(),
  appVersion: text("app_version").notNull(),
  receivedOn: date("received_on").notNull().defaultNow(),
  status: text("status").notNull().default("new"),
}, (t) => [
  check("app_requests_name_length", sql`char_length(${t.name}) between 1 and 64`),
  // Enforced here as well as in the client: an unauthenticated free-text column
  // that accepts anything is a place to store anything. Same bet as corpus.ts.
  check("app_requests_name_charset", sql`${t.name} ~ '^[[:alnum:] +.&''’!:-]+$'`),
]);

export const requestSchema = z.object({
  schema: z.literal(1),
  name: z.string().trim().min(1).max(64),
  platform: z.enum(PLATFORMS),
  appVersion: z.string().min(1).max(32),
}).strict();
```

**The route**, following `/v1/contribute`'s discipline exactly — body capped
before parsing, nothing about the request logged except the parse outcome, and
the name reaching the webhook but never the log:

```ts
const requestLimiter = makeRateLimiter({ limit: 5, windowMs: 60 * 60 * 1000 });

app.post("/v1/app-request", async (c) => {
  if (!requestLimiter.allow(clientIp(c.req.raw, c.req.header("x-forwarded-for")))) {
    return c.json({ error: "rate_limited" }, 429);
  }
  const raw = await c.req.text().catch(() => null);
  if (raw == null || raw.length > 2_048) return c.json({ error: "bad_request" }, 400);

  const parsed = requestSchema.safeParse(JSON.parse(raw));
  if (!parsed.success) {
    // Paths only. A message could echo the rejected value.
    log.info({ paths: parsed.error.issues.map((i) => i.path.join(".")) },
      "app request rejected");
    return c.json({ error: "bad_request" }, 400);
  }
  await requests.record(parsed.data);
  requestsToday += 1;
  // The one place the name goes besides the table. Not log.info — see log.ts.
  await alert(`app requested: ${parsed.data.name} (${parsed.data.platform})`);
  return c.json({ ok: true }, 202);
});
```

**The row's states**, which is most of the UI work:

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Composing: tap "Request an app"
    Composing --> Idle: cancel
    Composing --> Invalid: empty / too long / bad characters
    Invalid --> Composing
    Composing --> Sending: Send, name not latched
    Composing --> Thanked: Send, name already latched<br/>(no request goes out)
    Sending --> Thanked: 202
    Sending --> Failed: 4xx / 5xx / offline
    Failed --> Composing: "Try again"
    Thanked --> Idle: dismiss

    note right of Thanked
        One of three messages, chosen by
        what we know about the app, not
        by which arrow arrived here.
    end note
```

## Risks And Open Questions

- **An unauthenticated free-text endpoint is a place to put text.** The
  length cap, the charset CHECK and the rate limiter make it a poor one, but not
  a zero. The residual risk is 64 alphanumeric characters at 5/hour/IP landing in
  a private table that is never rendered anywhere. Accepted, and the reason
  `status` exists: nothing from this table ever influences the catalog without a
  human reading it.
- **We publish nothing back, so a requester never learns the outcome — until
  their app ships.** Settled: the arrival notice reads the local latch on a new
  build and says so in-app, which covers every requester still holding the app.
  It does not cover someone who requested and then deleted; that is the accepted
  loss, and the email field is the only thing that would fix it. See "The email
  question" for what that costs.
- **The privacy copy has to change before the code ships, not after.**
  `privacy.md` says so itself: "If a future version ever collects or transmits
  more than what's described here, this page will be updated **before** that
  happens" ([:197](../../site/src/pages/privacy.md:197)). The site deploys from
  `main` on push, so ordering is a real constraint on the merge, not a nicety.
- **Requests will arrive for apps we cannot support.** Apps with no usable URL
  scheme are the known case. Settled: absorbed silently for now (Ananta). The
  sheet says nothing about it, because a caveat aimed at the minority would cost
  a third of a three-sentence sheet read by everyone. Revisit if the share of
  unfulfillable requests turns out to be large.
- **Does a Discord webhook scale as a triage inbox, and is it the right one?**
  Two problems in one. Volume: fine at ten a week, useless at a hundred. Home:
  the existing `ALERT_WEBHOOK` is an operations channel, and user requests do not
  belong beside "OpenRouter rejected the management key". Settled for now — one
  `alert()` per request, a count in the daily summary, and a `TODO` at the call
  site. Note the constraint any better answer has to respect: the daily summary
  is a **log line**, so it can carry the count but never the names. A real fix is
  a second webhook or a daily digest POST that reads the day's rows back out of
  the table.
- **Should the request appear in onboarding too?** Settled by 0061's
  architecture rather than by argument: `PickAppStep` embeds `TrackedAppsView`,
  so the search empty state and the end-of-list row are already there. Nothing
  onboarding-specific gets built. The original worry — that a request affordance
  would compete with the list that step exists to get one tap on — is largely
  answered by the empty state only appearing once a search has failed, though it
  is still the first thing to suspect if onboarding completion moves.
- **macOS is untouched and its ceiling is different.**
  [`MacAppPicker`](../../AttentionMirrorMac/MacAppPicker.swift) enumerates
  installed apps and has no catalog ceiling at all, so the row would be
  meaningless there. Named so the asymmetry is a decision.
- **The name we receive may not identify an app.** "Twitter" versus "X", a
  misspelling, a local-market app we have never heard of. Settled: we absorb it.
  Triage already includes finding and testing a URL scheme on a device, so
  resolving an ambiguous name is a small addition to a step that exists anyway.
  The alternatives were declined above.
- **`.other` in the corpus is about to get a second meaning.** Post-0059 it
  meant "grandfathered custom app". If the catalog starts growing between
  releases it will also mean "an app newer than this build's `AppCode`". The doc
  comment at [`ResearchPayload.swift:19`](../../AttentionMirror/Core/ResearchPayload.swift:19)
  should absorb that when, and only when, a remote catalog ships.

## Implementation Checklist

- [x] Add `AttentionMirror/Help/AppRequest.swift` — `normalize`, `alreadySent`, `submit`, `post`, and the `Body` shape. Base URL from an `Info.plist` override with a compiled default of the **production desk**, mirroring the override shape of [`ResearchContribution.corpusBaseURL`](../../AttentionMirror/Core/ResearchContribution.swift:34) but not its host.
- [x] Add `case appRequested = "app.requested"` to [`AnalyticsEvent`](../../AttentionMirror/Core/UsageAnalytics.swift:8), and `appRequestFailed` to the `FailureLog` code list.
- [x] Add the request button at the bottom of every list in [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift) — search results, the empty state, and the full browse list alike. With a search active, label it `Request "<query>"` and pre-fill the sheet from `query`. Comment it with 0065's reasoning: 0059 declined a request surface and 0061 re-declined it, and this reverses both at Ananta's instruction.
- [x] Update the surviving 0059 tombstone comment in [`OnboardingFlow.swift:190`](../../AttentionMirror/Onboarding/OnboardingFlow.swift:190) so it no longer says nothing replaced the deleted form. No new onboarding surface is needed — that step embeds `TrackedAppsView`. Note that `OnboardingFlow` currently has **no callers** (the app root drops straight onto `TargetsListView`), so this is an edit to code that does not run and cannot be checked on device until onboarding is re-enabled before launch.
- [x] Build the request sheet: one `TextField`, a live character count, Send disabled until `normalize` succeeds, and the Composing / Sending / Thanked / Failed states. The Thanked message is chosen by the catalog → wishlist → generic ladder, independently of whether a POST went out.
- [x] Copy: the signed-off strings verbatim, from the table in Example Code, including the three distinct "sent" variants (unknown, on the wishlist, already in the catalog). No tracked-sites hint, no caveat about unsupportable apps, no "we'll add it". No em dashes.
- [x] Promote the wishlist comment in [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift) to a `wishlist: [Wish]` array (name, category, tried scheme). Data only, never rendered as catalog rows. Update `WANTED_RE` in [`scripts/check-schemes.py`](../../scripts/check-schemes.py) in the same commit, or its zero-entries guard fires.
- [x] One name matcher (case- and whitespace-insensitive, punctuation stripped) with three callers: the catalog check, the wishlist check, and the arrival notice. Written and tested once.
- [x] Add `aliases: [String]` to `SchemeRegistry.Entry` and `Wish`, and populate the obvious ones (Twitter, HBO Max, Insta, Snap, and every rename the catalog has absorbed).
- [x] Teach [`AppSearch`](../../AttentionMirror/Targets/AppSearch.swift) to filter and rank on name **plus** aliases, leaving `indexLetter` and the browse sort on the name alone. Show the matched alias under the row name so an alias hit is legible.
- [x] **The arrival notice, in this PR** (promoted from follow-up by the "sent" copy): on launch, match `appRequest.sent` against `SchemeRegistry.known`, and drop the matched name from the latch once shown. It renders as **a row in the "Your mirrors" list** in [`TargetsListView`](../../AttentionMirror/Targets/TargetsListView.swift:301), styled like an app row, tapping straight into setup (Ananta, this pass). Not a top banner — that space already belongs to `PausedBanner` ([:279](../../AttentionMirror/Targets/TargetsListView.swift:279)) and a second one stacked above the mirrors is furniture. Not a launch sheet either: it would fight `ReflectionContainer`'s `fullScreenCover` for presentation, and SwiftUI is unreliable about stacking those.
- [x] Server: `server/src/requests.ts` with the `app_requests` table, both CHECK constraints, `requestSchema`, and `makeRequests(db).record`.
- [x] Server: a drizzle migration (`0007_app_requests.sql` — 0003 to 0005 landed with the catalog expansion, 0006 with the delivery ledger) and a snapshot refresh.
- [x] Server: the `POST /v1/app-request` route in [`index.ts`](../../server/src/index.ts), with its own `makeRateLimiter` at 5/hour, a 2 KiB body cap, paths-only rejection logging, and the `alert()` call.
- [x] Server: add `requestsToday` (a **count**, never names — the summary is a log line) to the daily summary cron, plus a `TODO` at the `alert()` call recording that user requests are sharing an operations webhook and what the better homes are.
- [x] Server: add `name` and `*.name` to [`REDACT_PATHS`](../../server/src/log.ts:7) so a future careless `log.info({ …parsed.data })` cannot leak the field.
- [x] Tests (server): `requests.test.ts` — schema accepts a good name, rejects over-64, rejects an unknown key (`strict()`), rejects a name with a newline or an `@`, and the limiter refuses the sixth call in a window.
- [x] Tests (server): extend `log.test.ts` to assert `name` is redacted.
- [x] Tests (app): `AppRequestTests` — `normalize` accepts `Disney+` and `Yahoo! Finance`, rejects empty / 65 chars / a newline / an email address; `submit` returns `nil` and sends nothing on a duplicate; a failing `send` records a failure code and does not latch.
- [ ] Verify the CHECK constraints against a real Postgres in `scripts/verify-corpus.sh`'s style (SQL semantics are not something a mock attests to — [corpus.test.ts:7](../../server/test/corpus.test.ts)).
- [x] `privacy.md`: retitle "The three things the app can send" to four, add section 4 describing exactly this payload (name, platform, app version; no identifier; not gated on a consent toggle because it is user-initiated each time), and narrow the bold sentence at [:191](../../site/src/pages/privacy.md:191) to reflections, journal entries and transcripts.
- [x] Confirm no App Store privacy-label change is needed, and record the reasoning (Apple's optional-feedback-form exemption) as a doc comment on `AppRequest` so the next person adding a field knows what it would cost. Name the email field specifically: it is the one addition that flips the label.
- [x] Update the [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift:38) header comment: the ceiling now has a pressure valve, and requests are the input to growing it.
- [x] Supersession note on [0059](0059_%5B_%5D_CATALOG_ONLY_APP_TRACKING.md): its "no replacement surface of any kind" recommendation and its Option B analysis are superseded here.
- [x] Merge order: the site deploys from `main` on push, so land the `privacy.md` change in the same PR as the code, never after.

## Validation Checklist

- [ ] The end-of-list row appears in Settings → Add a mirror and opens the sheet with an empty field.
- [ ] Searching for an app that is not in the catalog shows the empty state with a request button, and the sheet opens with the search text already in the field.
- [ ] **Deferred until onboarding is re-enabled:** the request button reads correctly inside "Connect your first app", and that step still reads as one clear instruction. `OnboardingFlow` has no callers today, so this cannot be run now.
- [ ] Send with an empty field is impossible; 65 characters is refused with a visible reason; `hello@example.com` is refused.
- [ ] A real request lands: the row appears in `app_requests` with today's `received_on`, and the webhook fires with the name.
- [ ] The desk's log for that request contains **no** name. `grep` the deploy log for the submitted string and find nothing.
- [ ] A duplicate request for the same name sends nothing (check the desk) and shows the user the same confirmation as the first time.
- [ ] The sixth request within an hour from one device returns 429 and the sheet shows a plain failure, not a crash.
- [ ] Airplane mode: Send fails, the sheet offers "Try again", and nothing is latched — the same name can still be sent once connectivity returns.
- [ ] `app.requested` fires once per accepted request and never on a duplicate or a failure. Not device-observable while `TELEMETRYDECK_APP_ID` is empty in `Signing.xcconfig`, so verify by inspection like 0059 did.
- [ ] A forged request with a 500-character name is rejected by the route; if it were not, the CHECK constraint rejects it at the database. Verify the second half by hand against Postgres, with the zod layer bypassed.
- [ ] `privacy.md` on the deployed site lists four things the app can send, and the "words you write" sentence names reflections rather than everything.
- [ ] The App Store privacy label is unchanged from the previous submission. Re-read the four optional-disclosure criteria against the shipped sheet before submitting.
- [ ] Full app suite and `server-ci` both green, including the new redaction assertion.
- [ ] On device: the sheet reads as complete, the confirmation does not imply a reply, and the tracked-sites sentence is discoverable rather than buried.

## References

**In this repository**

- [0059 — Catalog Only App Tracking](0059_%5B_%5D_CATALOG_ONLY_APP_TRACKING.md), whose Option B this reverses
- [0052 — Anonymous Telemetry And The Attention Corpus](0052_%5B_%5D_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md), the three-stream consent model this adds a fourth item to
- [0051 — Bug Tracking, Crash And Failure Logging](0051_%5B_%5D_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md), which built the "Report a problem" path
- [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift) — "Add a mirror", rebuilt search-first by 0061
- [`SchemeRegistry.known`](../../AttentionMirror/Core/SchemeRegistry.swift) — the 145-app ceiling, and the ~75-app wishlist below it
- [`ResearchContribution.swift`](../../AttentionMirror/Core/ResearchContribution.swift) — the transport to copy
- [`BugReport.swift`](../../AttentionMirror/Help/BugReport.swift) — the "we transmit nothing" precedent
- [`server/src/index.ts`](../../server/src/index.ts) — `/v1/contribute`'s handler discipline and `alert()`
- [`server/src/corpus.ts`](../../server/src/corpus.ts) — enforce-it-twice via CHECK constraints
- [`server/src/ratelimit.ts`](../../server/src/ratelimit.ts) — salted, unlogged, per-boot IP buckets
- [`site/src/pages/privacy.md`](../../site/src/pages/privacy.md) — the copy that has to change first

**External**

- [Apple — App Privacy Details](https://developer.apple.com/app-store/app-privacy-details/) — the optional-feedback-form exemption and the "if you ask for an email you must disclose it" line
- [Apple — App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) — guideline 1.2, and why it does not apply here
- [Apple — MFMailComposeViewController](https://developer.apple.com/documentation/messageui/mfmailcomposeviewcontroller) — Apple Mail only
- [Goodbye MFMailComposeViewController?](https://chris-mash.medium.com/goodbye-mfmailcomposeviewcontroller-4d9778e8d862) — the default-mail-app problem since iOS 14
- [Feedback tool pricing comparison, 2026](https://quackback.io/blog/feedback-tool-pricing-comparison) — Canny and Featurebase from $29/seat/month
- [Fider](https://fider.io) — the self-hosted open-source board
- [Opal community forum](https://community.opal.so/) — a competitor's public feature-request board
- [one sec — apps without a URL scheme](https://tutorials.one-sec.app/en/articles/3378626) — the shape of the requests we cannot fulfil
- [Apple — iTunes Search API](https://performance-partners.apple.com/search-api) — the no-free-text picker, declined

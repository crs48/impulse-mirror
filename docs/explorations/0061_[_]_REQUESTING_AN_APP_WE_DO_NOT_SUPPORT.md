# Requesting An App We Do Not Support

## Problem Statement

Since [0059](0059_%5B_%5D_CATALOG_ONLY_APP_TRACKING.md) the shipped catalog is the
ceiling. [`SchemeRegistry.known`](../../AttentionMirror/Core/SchemeRegistry.swift:40)
holds 33 apps, the custom-app form is deleted, and an app that is not on that
list cannot be tracked at all. 0059 chose that ceiling to be *silent*, and left
a tombstone comment at
[`TrackedAppsView.swift:52`](../../AttentionMirror/Targets/TrackedAppsView.swift:52)
saying so in as many words:

> a request row (GitHub issue, mailto, site form) was weighed and declined,
> since each buys a thin signal for a permanent surface and, in two cases, an
> amendment to the published Contact copy. A more comprehensive answer comes
> later.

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

## Executive Summary

| | |
|---|---|
| **The ask** | A button and a field, in the app, that tells us which app is missing |
| **Already built** | The notification channel. [`alert()`](../../server/src/index.ts:56) POSTs to `ALERT_WEBHOOK` today; "notifies us" costs one call |
| **Already built** | The whole transport shape. [`ResearchContribution.post`](../../AttentionMirror/Core/ResearchContribution.swift:107) is an unauthenticated, header-free POST to a Railway desk with a rate limiter and a zod-validated body. Copy it |
| **The real cost** | Copy, not code. `privacy.md` gains a fourth thing the app can send, and its "we never receive the words you write" sentence has to be narrowed to reflections |
| **The trap** | An optional email field. Apple says a free-form field needs no privacy label, but a field you *ask* to hold an email does. One text field, no email, is the difference between zero label changes and two |
| **The other half** | A request we cannot fulfil for months is a worse experience than a silent ceiling. The supply side matters as much as the signal |
| **Good news on supply** | The app calls `openURL` and **never** `canOpenURL` — verified, zero hits. So `LSApplicationQueriesSchemes` does *not* gate adding an app, and a remotely-fetched catalog is technically open to us |
| **Recommended** | A "Request an app" row in `TrackedAppsView` → one capped name field → `POST /v1/app-request` on the desk → webhook alert. No email, no reply promise, no third party |

Not recommended: `mailto:` (publishes an address, dies on devices with no mail
account, gives us unstructured text), a hosted board (Canny/Featurebase at
$29/seat/month, a third party between the user and us), or `MFMailComposeViewController`
(Apple Mail only since iOS 14's default-mail-app setting).

## Current State In The Repository

### The dead end, exactly as it stands

```mermaid
flowchart TD
    U([User wants app X]) --> TAV["TrackedAppsView<br/>Settings → Apps you track"]
    TAV --> R{"X in SchemeRegistry.known?"}
    R -->|"yes, 1 of 33"| OPEN["open(row) → AppSetupView"]
    OPEN --> DONE([Tracked])
    R -->|"no"| NOTHING["nothing<br/>(0059 tombstone comment)"]
    NOTHING --> X([User leaves, we learn nothing])

    style NOTHING fill:#432,color:#fff
    style X fill:#533,color:#fff
```

The footer of that screen ends at "turn it back on anytime"
([TrackedAppsView.swift:44](../../AttentionMirror/Targets/TrackedAppsView.swift:44));
the comment where a request row would go sits immediately after it. That comment
location is the honest place for this feature — it is the exact moment a user
discovers the ceiling.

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
latent mismatch, and also a free half-built path — see Option E.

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

**5. `LSApplicationQueriesSchemes` does not gate the catalog.** `grep` for
`canOpenURL` across the Swift sources returns **zero hits** — the app only ever
calls `openURL` to deep-link back, and `openURL` requires no declaration. The
six declared query schemes ([project.yml:174](../../project.yml:174)) constrain
nothing about growing the catalog. This matters because it means the supply-side
fix (a remote catalog) is technically available whenever we want it, and the
only real couplings are `AppCode` (a new app reports as `.other` until client and
server both ship its code) and SF Symbol availability.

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

**E is the most elegant and the wrong first move.** The user shares an app from
the App Store into Attention Mirror; we get a canonical App Store id, no typing,
no free text, and therefore no privacy-label question at all. Two problems.
First, the friction is real: leave the app, open the App Store, search, share,
choose — against "type six letters". Second, the existing share extension
activates on any web URL and would currently offer to track `apps.apple.com` as
a *site*, so this needs a branch in `ShareViewController` regardless. Worth
building second, as the precision path, once we know whether the free-text names
are actually ambiguous in practice.

### A sixth option worth naming: no free text at all

An in-app App Store search using the public
[iTunes Search API](https://performance-partners.apple.com/search-api)
(`entity=software`) would let the user *pick* rather than type. The response
carries `trackId`, `trackName` and `bundleId` — an exact identity, plus the
bundle id, which is a far better starting point for a scheme hunt than a
typo'd name. The user's search term goes to Apple rather than to us, and what
reaches our server is three structured fields with no free text in them.

Declined for the first pass, recorded so it is not re-invented: it puts a
third-party API on the critical path of a feature whose whole job is "tell us a
name", it needs network to do the one thing a text field does offline, and it is
**not a supported developer API**. It is a real, Apple-run, unauthenticated HTTP
endpoint, but it is published for the affiliate programme, rate-limited around
20 requests a minute per address, and carries no compatibility promise — it can
throttle or change shape without a deprecation cycle, and there is no forum to
complain to when it does. That is a different risk class from the share path,
which is a first-class iOS extension point we already use.

### What E and the sixth option are not

Both are frequently misread as replacing the catalog. They do not.
`SchemeRegistry.known` remains the list of apps a user can **track**; these
change only how a user tells us **which app is missing** — that is, they replace
the *typed name* in the request field, not the list above it. The request
endpoint is the same either way; only the body gets richer.

|  | Option C (recommended) | E · App Store share | Sixth · Search picker |
|---|---|---|---|
| What the user does | Types a name | Shares an App Store page to us | Searches and taps a result |
| What we receive | 64 chars of text | An exact App Store id | `trackId` + `trackName` + `bundleId` |
| Ambiguity | "Twitter" or "X"? A typo? | None | None |
| Apple support | n/a | First-class extension point, already built | Affiliate API, no compatibility promise |
| Friction | Lowest | Highest (App Store detour) | Low, but needs network |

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

    U->>App: Settings → Apps you track → "Request an app"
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

1. **Two entry points**, both quiet. A row in `TrackedAppsView` exactly where the
   0059 tombstone comment sits, and **footer text** under `PickAppStep`'s list in
   onboarding — not a row there. Onboarding is where the ceiling binds hardest
   (a user picking their *first* app who cannot find it is the one most likely to
   leave and never be heard from), so the signal is worth catching; a row with a
   plus icon would compete with the list that step exists to get one tap on,
   which is why it is text. Revisit if onboarding completion dips.
2. **One field.** An app name, capped at 64 characters, trimmed, charset-limited.
   No email, no name, no free-form "anything else". This is what keeps the App
   Store privacy label unchanged, and it is a hard design constraint, not a
   starting point. (For what an optional email would cost, see "The email
   question" below — it is a bigger change than it looks and it is the reason
   this rule is stated as a rule.)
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

And the honest companion, in the same sheet, in one sentence: if the app has a
website, tracked sites already work today.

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

**Explicitly not in this pass:** an optional email field, a public board, the
App Store share path (Option E), the iTunes Search picker, macOS
(`MacAppPicker` is a separate product decision), and the remote catalog.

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
treat the unreachable-lapsed-user as an accepted loss. Scheduled as a follow-up
rather than part of the first PR — it has no value until at least one requested
app has actually shipped. The email analysis below is kept as the record of what
was declined and what it would cost to change our minds.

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

/// "Request an app" (0061) — the pressure valve on 0059's catalog ceiling.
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

**The sheet.** Note what the copy does and does not promise.

```swift
Section {
    Button {
        showingRequest = true
    } label: {
        Label("Request an app", systemImage: "plus.bubble")
    }
} footer: {
    Text("Missing an app? Tell us its name and we'll look at adding it. New apps arrive in updates. If it has a website, you can track that today under Sites you track.")
}
```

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
// server/src/requests.ts (0061)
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
    Composing --> Sending: Send
    Sending --> Thanked: 202
    Sending --> Failed: 4xx / 5xx / offline
    Failed --> Composing: "Try again"
    Thanked --> Idle: dismiss
    Thanked --> AlreadySent: same name again
    AlreadySent --> Idle: "You already asked for this"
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
- **Should the request appear in onboarding too?** Settled: yes, as footer text
  under `PickAppStep`'s list, not as a row. The reasoning cuts both ways and is
  worth keeping visible — onboarding is the highest-signal moment (the user who
  cannot find their first app is the one we otherwise never hear from) and also
  the most fragile one (that step exists to get exactly one tap). Footer text
  catches the signal without competing with the list. 0059 shortened that step
  deliberately, so if onboarding completion moves after this ships, this is the
  first thing to suspect.
- **macOS is untouched and its ceiling is different.**
  [`MacAppPicker`](../../AttentionMirrorMac/MacAppPicker.swift) enumerates
  installed apps and has no catalog ceiling at all, so the row would be
  meaningless there. Named so the asymmetry is a decision.
- **The name we receive may not identify an app.** "Twitter" versus "X",
  "Threads" versus the `barcelona://` scheme, a misspelling, a local-market app.
  This is precisely the ambiguity Option E and the iTunes Search picker remove,
  and the argument for scheduling one of them once we have seen real data.
- **`.other` in the corpus is about to get a second meaning.** Post-0059 it
  meant "grandfathered custom app". If the catalog starts growing between
  releases it will also mean "an app newer than this build's `AppCode`". The doc
  comment at [`ResearchPayload.swift:19`](../../AttentionMirror/Core/ResearchPayload.swift:19)
  should absorb that when, and only when, a remote catalog ships.

## Implementation Checklist

- [ ] Add `AttentionMirror/Help/AppRequest.swift` — `normalize`, `alreadySent`, `submit`, `post`, and the `Body` shape. Base URL from an `Info.plist` override with a compiled default, mirroring [`ResearchContribution.corpusBaseURL`](../../AttentionMirror/Core/ResearchContribution.swift:34).
- [ ] Add `case appRequested = "app.requested"` to [`AnalyticsEvent`](../../AttentionMirror/Core/UsageAnalytics.swift:8), and `appRequestFailed` to the `FailureLog` code list.
- [ ] Add the "Request an app" section to [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift:52), replacing the 0059 tombstone comment with a comment recording that 0061 reversed it and why.
- [ ] Add footer text (not a row) under [`PickAppStep`](../../AttentionMirror/Onboarding/OnboardingFlow.swift:174)'s list opening the same sheet, replacing that file's 0059 comment too.
- [ ] Build the request sheet: one `TextField`, a live character count, Send disabled until `normalize` succeeds, and the Sending / Thanked / Failed / AlreadySent states from the state diagram.
- [ ] Copy pass on the sheet: no reply promise, no "we'll add it", no caveat about unsupportable apps, one clause pointing at tracked sites, one clause saying this is the only thing typed here that we receive. No em dashes.
- [ ] Server: `server/src/requests.ts` with the `app_requests` table, both CHECK constraints, `requestSchema`, and `makeRequests(db).record`.
- [ ] Server: a drizzle migration (`0003_app_requests.sql`) and a snapshot refresh.
- [ ] Server: the `POST /v1/app-request` route in [`index.ts`](../../server/src/index.ts), with its own `makeRateLimiter` at 5/hour, a 2 KiB body cap, paths-only rejection logging, and the `alert()` call.
- [ ] Server: add `requestsToday` (a **count**, never names — the summary is a log line) to the daily summary cron, plus a `TODO` at the `alert()` call recording that user requests are sharing an operations webhook and what the better homes are.
- [ ] Server: add `name` and `*.name` to [`REDACT_PATHS`](../../server/src/log.ts:7) so a future careless `log.info({ …parsed.data })` cannot leak the field.
- [ ] Tests (server): `requests.test.ts` — schema accepts a good name, rejects over-64, rejects an unknown key (`strict()`), rejects a name with a newline or an `@`, and the limiter refuses the sixth call in a window.
- [ ] Tests (server): extend `log.test.ts` to assert `name` is redacted.
- [ ] Tests (app): `AppRequestTests` — `normalize` accepts `Disney+` and `Yahoo! Finance`, rejects empty / 65 chars / a newline / an email address; `submit` returns `nil` and sends nothing on a duplicate; a failing `send` records a failure code and does not latch.
- [ ] Verify the CHECK constraints against a real Postgres in `scripts/verify-corpus.sh`'s style (SQL semantics are not something a mock attests to — [corpus.test.ts:7](../../server/test/corpus.test.ts)).
- [ ] `privacy.md`: retitle "The three things the app can send" to four, add section 4 describing exactly this payload (name, platform, app version; no identifier; not gated on a consent toggle because it is user-initiated each time), and narrow the bold sentence at [:191](../../site/src/pages/privacy.md:191) to reflections, journal entries and transcripts.
- [ ] Confirm no App Store privacy-label change is needed, and record the reasoning (Apple's optional-feedback-form exemption) as a doc comment on `AppRequest` so the next person adding a field knows what it would cost. Name the email field specifically: it is the one addition that flips the label.
- [ ] **Follow-up, not this PR:** the arrival notice. On first launch after an update, match `appRequest.sent` against `SchemeRegistry.known` (case- and whitespace-insensitive, plus an alias table for "Twitter" → "X"), show a banner offering setup, and drop the matched name from the latch. No value until a requested app has actually shipped.
- [ ] Update the [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift:38) header comment: the ceiling now has a pressure valve, and requests are the input to growing it.
- [ ] Supersession note on [0059](0059_%5B_%5D_CATALOG_ONLY_APP_TRACKING.md): its "no replacement surface of any kind" recommendation and its Option B analysis are superseded here.
- [ ] Merge order: the site deploys from `main` on push, so land the `privacy.md` change in the same PR as the code, never after.

## Validation Checklist

- [ ] The row appears in Settings → Apps you track, below the catalog, and the sheet opens.
- [ ] Onboarding's "Connect your first app" still reads as one clear instruction with the footer text present, and the list is still the obvious thing to tap.
- [ ] Send with an empty field is impossible; 65 characters is refused with a visible reason; `hello@example.com` is refused.
- [ ] A real request lands: the row appears in `app_requests` with today's `received_on`, and the webhook fires with the name.
- [ ] The desk's log for that request contains **no** name. `grep` the deploy log for the submitted string and find nothing.
- [ ] A duplicate request for the same name sends nothing and shows the already-asked state.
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
- [`TrackedAppsView.swift:52`](../../AttentionMirror/Targets/TrackedAppsView.swift:52) — the tombstone comment this replaces
- [`SchemeRegistry.known`](../../AttentionMirror/Core/SchemeRegistry.swift:40) — the 33-app ceiling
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
- [Apple — iTunes Search API](https://performance-partners.apple.com/search-api) — the no-free-text phase 3

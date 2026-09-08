# iCloud Shortcut Links: How They Work, And Why They Still Can't Carry Our Setup

## Problem Statement

Ananta shared an `icloud.com/shortcuts/...` link (the "Grok AI Chat" shortcut,
with the polished Add Shortcut sheet) and asked two questions:

1. **How do these links actually work?**
2. **Is that something Attention Mirror could use?**

Attention Mirror's biggest UX liability is Shortcuts setup friction: the user
must hand-build one personal automation per tracked app ("When Instagram Is
Opened → run *Reflect Before Opening (Per App)* → select Instagram → Ask
Before Running off"). Anything that could turn that into "tap a link, tap Add"
would be transformative. Two prior docs (0014, 0032) concluded a shortcut link
cannot do this; 0032 declared the question "closed for good." This doc is the
mechanism-level deep dive that documents *why*, using the live CloudKit record
behind the shared link — so the closed question stays closed with receipts,
and so we know precisely what the links *can* do if we ever want them for
something smaller.

## Executive Summary

An iCloud shortcut link is a **public CloudKit record** (`recordType:
SharedShortcut`) in Apple's `com.apple.shortcuts` container. The web page is a
viewer over that record; the "Add Shortcut" button hands an **Apple-signed
`.shortcut` file** to the Shortcuts app, which verifies the signature and
copies it into the user's library. Links are minted only by a human tapping
Share → Copy iCloud Link on a device; there is no publishing API.

The decisive constraint, reconfirmed: **a link carries a shortcut, never an
automation**. Personal automations — the "When *app* Is Opened" trigger that
is the entire hard part of our setup — cannot be shared, exported, imported,
or deep-linked into existence by any mechanism Apple offers. And our action
side needs no link at all: `ReflectBeforeOpeningIntent` is an auto-registered
App Intent, already one tap away inside the automation editor. A shared
shortcut would add a redundant library entry that still leaves the user
building the automation by hand — the same "false hope" trap 0014 named.

There is a second, repo-specific blocker nobody had written down yet: our
per-app action's parameter is a `TargetAppEntity` resolved against the user's
**local** `Target.id` UUIDs. A pre-made shared shortcut cannot be pre-bound to
"Instagram" because that UUID doesn't exist until the user's own device
creates it. Even the small thing a link could theoretically ship — a
pre-configured action — is impossible for our per-app intent.

**Recommendation: adopt nothing.** The link mechanism has no leverage on our
setup friction. The residual uses (a manual-journaling shortcut, an Action
button binding) are equally well served by the in-app actions users already
have. Keep 0032's question closed.

## Current State In The Repository

Mapped in full; the relevant seams:

- **Intents** — `AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift`
  (per-app action, optional `target: TargetAppEntity?` parameter, the "One
  Sec pattern" warning title) and `Intents/ReflectAllAppsIntent.swift`
  (parameterless all-apps action). Both are code-declared App Intents; iOS
  registers them automatically. There is deliberately **no
  `AppShortcutsProvider`** — 0031 deleted it on-device because the
  auto-suggested, non-editable duplicate caused users to bind the wrong
  action.
- **The Shortcuts-facing target ID** — `Intents/TargetAppEntity.swift`
  bridges `Target.id` (a per-user `@Attribute(.unique) UUID` in
  `Model/Target.swift`) into the automation's App field.
  `TargetAppQuery` resolves those UUIDs from `TargetStore.shared.all()`.
  The UUID stored inside the user's automation is the persistent contract
  (why `SchemaHistory` migrations must preserve it).
- **Setup UX today** — empty home → `Targets/TrackedAppsView.swift` catalog →
  `Help/AppSetupView.swift`, which is one sentence of instructions plus an
  **Open Shortcuts** button (`Core/ShortcutsApp.swift`,
  `shortcuts://automations` — the only `shortcuts://` URL we use; there is
  no deep link to the new-automation screen). Verification is
  `Core/AutomationVerification.swift` flipping a "Test" chip to "✓ Working"
  when the automation first fires. Onboarding (`Onboarding/OnboardingFlow.swift`)
  exists but is disabled (`AttentionMirrorApp.swift:191`).
- **Prior art in docs** —
  - `0014_[_]_SETUP_HELP_AND_TROUBLESHOOTING.md`: iCloud link verdict
    "Skip / optional shave"; top risk "iCloud-share false hope."
  - `0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md` Option 3: "Installs a
    **shortcut**, never an **automation**… Not a transport for our trigger."
    Closes the auto-create-the-automation search for good.
  - `0031_[x]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md`: "the 'unique link'
    instinct is right about identity but wrong about transport."
  - `0011_[x]_ONBOARDING_FLOW.md`: the trigger "must be created manually…
    no API, no importable automation, no reliable deep link."
  - `0059_[_]_CATALOG_ONLY_APP_TRACKING.md` Option D: rejected
    `shortcuts://run-shortcut` workarounds ("a second Shortcut per app").

## External Research

### Anatomy of a share link

`https://www.icloud.com/shortcuts/03ebe62fe28343659912a88ee7d52b85` is a
thin web viewer. Swapping `/shortcuts/` for `/shortcuts/api/records/` returns
the raw CloudKit record, no auth required. Fetched live for this doc
(2026-08-06), abridged:

```json
{
  "recordName": "03EBE62F-E283-4365-9912-A88EE7D52B85",
  "recordType": "SharedShortcut",
  "created":  { "timestamp": 1783708371588 },          // ≈ 2026-07-10, matches "Shared July 10, 2026"
  "fields": {
    "name":        { "value": "Grok AI Chat" },
    "icon":        { "type": "ASSETID", "value": { "downloadURL": "https://cvws.icloud-content.com/..." } },
    "icon_glyph":  { "value": 59767 },
    "icon_color":  { "value": 255 },
    "shortcut":       { "type": "ASSETID", "value": { "downloadURL": "..." } },   // unsigned plist
    "signedShortcut": { "type": "ASSETID", "value": { "downloadURL": "..." } },   // what devices import
    "signingStatus": { "value": "APPROVED" },
    "signingCertificateExpirationDate": { "value": 1817493038000 },               // ≈ 2027-08
    "maliciousScanningContentVersion": { "value": 1 }
  }
}
```

What the fields reveal about the pipeline:

- **Sharing is server-mediated signing.** When a user taps Share → Copy
  iCloud Link, the device uploads the shortcut plist; Apple's service scans
  it (`maliciousScanningContentVersion`), signs it, and stores both the
  unsigned and signed assets. Since iOS 15, devices only import **signed**
  shortcuts (the `signedShortcut` asset); the unsigned plist is what
  third-party decompilers read.
- **The Add flow**: link → web viewer (name, icon, "Say Siri…" hint,
  Add Shortcut button) → opens the Shortcuts app → downloads the signed
  asset from `cvws.icloud-content.com` → verifies Apple's signature →
  copies into the library. The library copy is a snapshot; it does not stay
  linked to the record.
- **Signatures expire.** `signingCertificateExpirationDate` on this record
  is about a year out. Combined with the March 2021 incident where every
  older share link suddenly returned "Shortcut Not Found" until Apple
  fixed it server-side, links are best treated as ephemeral distribution,
  not durable infrastructure.

### The `shortcuts://` URL scheme (documented by Apple)

- `shortcuts://import-shortcut?url=[url-to-.shortcut]&name=[name]&silent=true`
  — import a shortcut file from any URL. Post-iOS-15 the file must be
  Apple-signed, so in practice the `url` points at an iCloud share link's
  asset; you cannot self-host an unsigned `.shortcut` and import it.
- `shortcuts://open-shortcut?name=`, `shortcuts://run-shortcut?name=&input=`,
  `shortcuts://create-shortcut`, `shortcuts://automations` (the one we use).
- **Nothing for automations.** No create, no import, no deep link to the
  new-automation form. `shortcuts://create-automation` circulates in blog
  posts but is undocumented and unreliable (noted in `ShortcutsApp.swift`).

### What can and cannot cross the link boundary

Confirmed across Apple's sharing docs and community reporting: shortcuts
(actions, their configured parameters, icon, name) travel; **personal
automations do not** — the Automations tab has no share affordance at all,
and no file format or URL exists for them. Focus-mode and time-of-day
triggers are equally unshareable. This is a deliberate security posture:
automations run without confirmation, so Apple requires the owner to build
the trigger by hand.

### Prior art: one sec (the closest competitor)

one sec's own setup tutorial is the strongest external confirmation. Their
pre-iOS-17 guide had users import a helper shortcut; their current guide
drops the import entirely: create a personal automation → trigger **App** →
pick the app → add the **"Activate one sec"** App Intent action → re-select
the app on the action → Ask Before Running off. One automation per app,
built by hand, every step manual — exactly our flow, with the same
"must re-select the app on the action" wart our `parameterSummary` warning
addresses. If a link could remove that work, the best-resourced app in this
category would be using it. They aren't, because it can't.

## Key Findings

1. **A share link is public CloudKit plus Apple signing.** Anyone can read
   the record and download the plist; only Apple can mint a link, and only
   from the Shortcuts app's share sheet. No publishing API, no CI-friendly
   pipeline, and history (March 2021 mass link breakage; signing
   certificates with expiry dates) says links rot.
2. **Links move shortcuts; our friction is an automation.** The trigger is
   unshareable by design. This is the same conclusion as 0014/0032, now
   grounded in the actual record format and Apple's documented URL scheme.
3. **Our action needs no distribution.** App Intents self-register on app
   install. "Reflect Before Opening (Per App)" is already one search away
   inside the automation editor — a shared shortcut wrapping it would be a
   second copy of something the user already has, recreating the
   duplicate-action confusion that made 0031 delete the
   `AppShortcutsProvider`.
4. **Per-app pre-configuration is impossible for us specifically.** The
   action's App field stores a `Target.id` UUID that exists only in the
   sharer's database. `TargetAppQuery` on the recipient's device cannot
   resolve it. A pre-bound "Reflect Before Instagram" shared shortcut is
   not just unhelpful, it is unbuildable.
5. **The polish in that screenshot is the web viewer, not a capability.**
   The attractive Add Shortcut sheet is Apple's UI for a library-copy
   operation. Nothing about it touches the Automations tab.

```mermaid
sequenceDiagram
    participant U as User
    participant W as icloud.com/shortcuts (web viewer)
    participant CK as CloudKit (com.apple.shortcuts)
    participant S as Shortcuts app

    U->>W: open share link
    W->>CK: GET /shortcuts/api/records/{id}
    CK-->>W: SharedShortcut record (name, icon, signed asset URL)
    W-->>U: preview + Add Shortcut button
    U->>S: tap Add Shortcut
    S->>CK: download signedShortcut asset
    S->>S: verify Apple signature
    S-->>U: shortcut copied into library
    Note over U,S: Ends here. The Automations tab is untouched.<br/>"When app Is Opened" still must be built by hand.
```

```mermaid
flowchart LR
    subgraph link["Can travel through a share link"]
        A[Shortcut actions + configured parameters]
        B[Name, icon, glyph, color]
    end
    subgraph nolink["Cannot travel, ever"]
        C["Personal automation trigger<br/>(When app Is Opened)"]
        D["'Ask Before Running' off"]
        E["Per-user entity bindings<br/>(our Target.id UUIDs)"]
    end
    subgraph noneed["Doesn't need to travel"]
        F["App Intent registration<br/>(automatic on app install)"]
    end
    C -->|the actual friction| X((setup pain))
    D --> X
    A -.->|redundant for us| F
```

## Options And Tradeoffs

| # | Option | What it would give | Why it fails or wins |
|---|--------|--------------------|----------------------|
| A | **Do nothing** (keep 0032's closure) | No new moving parts | Wins by default: every other row delivers ~zero on the real friction |
| B | Host an iCloud link to a shortcut wrapping *Reflect Before Opening (All Apps)* | A library entry the user could bind an automation to | The action is already in Add Action with zero parameters; the link adds a duplicate, a rot-prone external dependency, and no automation |
| C | Per-app pre-configured shared shortcuts | "Tap link for Instagram, link for YouTube…" | Unbuildable: the App field stores per-user `Target.id` UUIDs (Finding 4) |
| D | `shortcuts://import-shortcut` from our own hosting | Skip the web viewer | Requires an Apple-signed file, i.e. still an iCloud share link underneath; inherits everything wrong with B/C |
| E | Revive `AppShortcutsProvider` instead of links | Zero-setup *shortcut* availability | Already tried and deleted on device (0031): the non-editable suggestion made users bind the wrong action |
| F | Companion shortcuts via link (manual journaling, pause toggle, Action button) | Marginal power-user candy | Nothing here needs a link either; if we ever want these, they are App Intents first. Park until a user asks |
| G | **One link per catalog app** ("Reflect – Instagram"), user installs then builds the automation around it | Real step-shaving in the iOS 17 editor; kills the missing-App-field error | The strongest version of the idea; analyzed in depth below. Loses on a hand-run 33-link farm, a dual-ID entity migration, and a new silent-breakage mode |

### Option G in depth: one link per catalog app

Ananta's follow-up proposal (2026-08-06): mint an iCloud link for every app in
`SchemeRegistry.known` — "Reflect and then open Instagram" — so users install
the pre-made shortcut, then manually build the automation that runs it. This
is the variant people will keep reinventing, so it gets a full treatment.

**What it genuinely fixes.** In the iOS 17+ automation editor, the screen
right after trigger configuration is a picker of the user's *existing
shortcuts*. A pre-installed "Reflect – Instagram" appears one tap away there:
trigger → Run Immediately → tap the shortcut, done. No New Blank Automation,
no action search, no App-field binding. That erases the most common setup
error (the forgotten App field behind `SetupIncompleteView`) and several taps
of the flow our `AppSetupView` sentence describes. Unlike Options B–D, the
benefit is not zero.

**Correction to the naming.** The shortcut must NOT contain an *Open App*
action. In a "When Instagram Is Opened" automation, Instagram is already
opening; our intent runs background-first and the return trip is the
`urlScheme`. An Open App action in the chain is 0031's rejected M3 transport
returning through the side door: unconditional foreground plus the retrigger
loop. The shippable payload is exactly one action — *Reflect Before Opening
(Per App)*, pre-bound — nothing else.

**Why it is unbuildable today (Finding 4, sharpened).** The shared file
serializes the action's App parameter as the entity identifier: a random
per-user `Target.id` UUID. The sharer's "Instagram" UUID does not exist in
the recipient's `TargetStore`, so `TargetAppQuery.entities(for:)` cannot
resolve it and the shortcut arrives broken.

**The buildable variant: catalog-keyed identifiers.** Ananta's sharper
follow-up: does the entity need a local UUID at all? It does not — the UUID
is a wire-format choice, not a requirement. `TargetAppEntity.id` could be a
`String` catalog key ("instagram"), which is the same identity
`SchemeRegistry.Entry.id` already uses. Two refinements over the naive
"bind to the app URL":

- **Freeze the key; don't use the literal scheme.** The registry's own
  comments say schemes drift (Threads is `barcelona://`, X is still
  `twitter://`). If identity *is* the deep-link scheme, correcting a
  drifted scheme breaks every automation bound to the old string. Identity
  should be a frozen per-entry key, with the current scheme as mutable data
  beside it.
- **Dual-resolve during migration.** Existing automations store UUID-valued
  parameters; after the ID type changes to `String` they plausibly arrive
  as UUID strings, so `TargetAppQuery.entities(for:)` can branch:
  parses-as-UUID → legacy lookup by `Target.id`; otherwise catalog key →
  find-or-create local `Target`. Needs on-device proof (0031's lesson:
  believe nothing about the Shortcuts runtime until a device confirms it).

This isn't just link enablement — it removes fragility we carry today.
Because automations currently bind database UUIDs, `AppDatabase`'s
last-resort destructive reset orphans every automation the user built, and
every `SchemaHistory` migration is high-stakes precisely because it must
preserve `Target.id` values. Catalog-keyed entities decouple the Shortcuts
contract from database identity: automations survive resets, migrations,
and reinstalls. (Grandfathered pre-0059 custom targets have no catalog
entry; they'd keep resolving through the legacy-UUID branch.)

**Timing.** Onboarding is disabled because this is still an internal tool
(`AttentionMirrorApp.swift:191`); the blast radius of an entity re-key today
is a handful of automations on two people's phones. After launch it becomes
an expensive forever-contract change. If we ever want this, now is the
cheapest it will ever be.

**The operating cost.** Links are minted only by a human tapping Share on a
device — no API, no CI. That is a 33-link farm (and growing with the
catalog), re-minted for every change to the wrapped shortcut, under one
person's iCloud account, with signing certificates that expire (~1 year on
the inspected record) and a history of Apple invalidating old links en
masse (March 2021). Each install also adds a library entry the user may
later prune as "unused" — silently breaking their automation one layer away
from anything we can see. That two-layer breakage (automation → shortcut →
action, either link can snap) is exactly what one sec walked away from when
iOS 17 let automations call app intents directly; the industry direction is
*fewer* layers, not more.

```mermaid
flowchart TD
    subgraph today["Today (2 layers)"]
        T1["Automation<br/>When Instagram Is Opened"] --> T2["App Intent<br/>Reflect Before Opening (Per App)<br/>App field: user must bind"]
    end
    subgraph optg["Option G (3 layers)"]
        G1["Automation<br/>When Instagram Is Opened"] --> G2["Library shortcut<br/>'Reflect – Instagram'<br/>(installed from link, prunable)"]
        G2 --> G3["App Intent<br/>pre-bound via deterministic ID"]
    end
    T2 -.->|"failure: field unset<br/>(caught by SetupIncompleteView)"| F1((repairable))
    G2 -.->|"failure: user deletes shortcut<br/>(invisible to us)"| F2((silent))
```

**Verdict.** Split the proposal in two. The **entity re-key** (catalog-keyed
`TargetAppEntity.id`) stands on its own merits — it survives destructive
resets, de-fangs migrations, and happens to make pre-bound shortcuts
buildable — and is cheapest right now, while the app is internal. The
**link farm** remains a separate decision with unchanged economics: one
saved binding step and one prevented (already-repairable) error, against
33 hand-minted rot-prone links and a silent third-layer failure mode.
Do the first if a quick device spike confirms legacy-UUID resolution;
leave the second parked until there's evidence the App-field binding is
where real users actually fall down.

## Head-To-Head: Status Quo vs Re-Key vs Link Farm

The three live candidates, compared on UX, tradeoffs, and risk. (The
All-Apps single automation stays available under every approach as the
low-setup escape hatch; it trades setup cost for a "which app?" prompt at
every reach, which 0031 judged the worse in-the-moment experience.)

- **S — Status quo.** UUID-keyed entity, user hand-builds each automation
  and binds the App field.
- **R — Re-key only.** Catalog-keyed entity, identical setup UX to S,
  durability gains only.
- **L — Re-key + link farm.** Option G in full: install "Reflect –
  Instagram" from an iCloud link, then build the automation to run it.

### Setup UX, tap by tap (iOS 17+ editor)

Every approach shares the same unavoidable prefix — the part Apple will not
let anyone automate (~8 taps): Shortcuts → Automation → **+** → App →
choose Instagram → Is Opened → Run Immediately → Next.

| | S / R (bind the action) | L (pick the shortcut) |
|---|---|---|
| Before Shortcuts | — | In our app: Get the shortcut → Add Shortcut → return (~4 taps, one context switch) |
| After the prefix | New Blank Automation → search "reflect" → pick *Reflect Before Opening (Per App)* → tap App field → pick Instagram (~7 taps incl. typing) | Tap **Reflect – Instagram** in the picker (1 tap) |
| Total per app | ~15 taps | ~13 taps |

The tap counts are nearly even; the difference is *quality* of steps. S/R's
steps are **recall** (know to search an action by name, know to bind its
field — the documented wart both we and one sec paper over with a ⚠️ in the
parameter title). L's steps are **recognition** (tap the thing named after
the app, in a consumer-grade Add sheet). L also converts the worst failure
(unset App field) into a non-error, and lets `AppSetupView` offer a button
instead of a paragraph.

What no approach changes: day-to-day interception UX is identical (same
intent, same gate, same return trip), the Test → ✓ Working chip works
identically (it fires on intent execution), and the per-app automation
prefix must be repeated by hand for every app, forever.

### Tradeoffs

| Dimension | S — status quo | R — re-key only | L — re-key + links |
|---|---|---|---|
| Setup UX | Baseline (recall-heavy, one trap) | Same as S | Slightly fewer taps, much less error-prone, more polished |
| Unset-App-field error | Possible; caught by `SetupIncompleteView` | Same as S | Structurally impossible |
| Wrong-app mislabeling (trigger ≠ bound app) | Possible, silent | Same | Possible, silent (pick wrong shortcut); ≈ even |
| Survives destructive reset / reinstall | **No — orphans every automation** | Yes | Yes |
| Migration stakes (`SchemaHistory` must preserve IDs) | High, forever | Removed | Removed |
| Layers that can break | 2 (automation → intent) | 2 | **3** (automation → library shortcut → intent); pruning the shortcut breaks silently |
| Engineering cost | Zero | ~1–2 days + device spike | R + in-app link table + `AppSetupView` rework |
| Ongoing ops | Zero | Zero | Hand-mint 33+ links, re-mint on every change, stale snapshots on users' devices never update |
| External dependencies | None | None | Apple's link infra: signing certs (~1 yr on the inspected record), 2021-style mass invalidation, one person's iCloud account |

### Risk register

| Risk | S | R | L | Notes |
|---|---|---|---|---|
| Automation orphaned by reset/reinstall | **High** | — | — | The reason R exists |
| Legacy-UUID automations fail to re-resolve after re-key | — | **Spike must prove this** | same | Blast radius today: two people's phones; after launch: everyone |
| Intent type/property rename breaks automations | Yes | Yes | Yes | Unchanged discipline (`ReflectBeforeOpeningIntent.swift` warnings) |
| Link rot / cert expiry / Apple invalidation | — | — | **High, recurring** | March 2021 precedent; ~1 yr cert on live record |
| User prunes "unused" library shortcut | — | — | **Silent break** | Invisible to us; S/R have no prunable layer |
| Stale installed snapshots after we change the shortcut | — | — | Yes | Library copies never update from the link |
| Manual mint pipeline (no API, no CI) | — | — | Yes | A per-release chore that scales with the catalog |
| Apple changes the automation editor | Yes | Yes | Yes | Shared, unavoidable |

```mermaid
quadrantChart
    title Setup-friction relief vs ongoing risk/cost
    x-axis Low ongoing risk and cost --> High ongoing risk and cost
    y-axis Little friction relief --> Much friction relief
    quadrant-1 Worth it if friction is the bottleneck
    quadrant-2 Ideal
    quadrant-3 Default
    quadrant-4 Avoid
    "S status quo": [0.15, 0.1]
    "R re-key only": [0.12, 0.18]
    "L re-key + links": [0.62, 0.55]
```

Reading: R barely moves the friction needle (its wins are durability, off
this chart's y-axis) at essentially no cost — do it for its own reasons. L
buys genuine friction relief but drags the whole ops/risk tail with it, and
the relief only touches the action-binding half of setup; the automation
prefix, the actual bottleneck, is identical in all three columns.

## Recommendation

> **Decision (Ananta, 2026-08-06):** links are ditched; this doc is the
> closure record. The catalog-key entity re-key proceeds on its own merits —
> design and plan in `0091_[x]_CATALOG_KEY_ENTITY_REKEY.md`. Ananta accepts
> rebinding existing automations, so the legacy-UUID dual-resolution is
> best-effort rather than a gate; data preservation via SchemaV4 is the hard
> requirement.

**Option A. Adopt nothing; keep the question closed.** iCloud shortcut links
are a distribution channel for a thing we don't need to distribute, and are
structurally incapable of carrying the thing we do. The per-app-link variant
(Option G) is the one version with real benefit, and it still loses on
operating cost. Its salvageable kernel is the **catalog-keyed entity ID**
(Option G's "buildable variant"): worth a device spike now on its own
merits — reset/migration robustness, not links — while the app is internal
and the re-key is nearly free. The setup friction budget
is better spent where 0014 pointed (richer guidance in `AppSetupView`, in
tension with 0031's minimalism — a separate discussion) or on 0032's Screen
Time / Family Controls de-risking track.

Concrete next steps are documentation-only: point future readers here from
the two places they'd start digging again.

## Risks And Open Questions

- **Recurring temptation.** The Add Shortcut sheet looks like an install
  flow; every new contributor (and every user who has seen one sec's old
  tutorial) will ask this question again. Mitigated by this doc plus the
  pointer comments in the checklist.
- **Apple could change the rules.** A future iOS could add shareable
  automations or an automation deep link (the undocumented
  `shortcuts://create-automation` hints they've considered it). Revisit only
  on an actual WWDC announcement, not on rumor.
- **Open question (out of scope):** whether `AppSetupView`'s single sentence
  is enough, given `SafariSetupView` ships numbered steps plus a live check.
  0031 chose minimalism; the "Test / ✓ Working" chip carries verification.
  If setup-abandonment ever shows up in feedback, that tension deserves its
  own exploration, not a link.

## Implementation Checklist

- [x] Add a one-line comment in `Core/ShortcutsApp.swift` pointing at this
      doc as the canonical "why no iCloud link / no import-shortcut" answer.
- [x] Note in `0014_[_]_SETUP_HELP_AND_TROUBLESHOOTING.md` (iCloud row) and
      `0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md` (Option 3) that 0092
      documents the mechanism behind their verdicts.
- [x] Entity re-key: superseded by decision — the re-key proceeds without a
      gating spike (Ananta accepts rebinding automations; 2026-08-06). The
      legacy-UUID branch ships as best-effort. Design, plan, and checklists
      live in `0091_[x]_CATALOG_KEY_ENTITY_REKEY.md`.

## Validation Checklist

- [x] `Core/ShortcutsApp.swift` comment references 0092.
- [x] 0014 and 0032 cross-reference 0092.
- [x] No code path in the app references `icloud.com/shortcuts` or
      `import-shortcut` (unchanged from today; `grep -r` returns docs only).

## References

- Live record inspected: `https://www.icloud.com/shortcuts/api/records/03ebe62fe28343659912a88ee7d52b85` (fetched 2026-08-06)
- Apple: [Share shortcuts on iPhone or iPad](https://support.apple.com/guide/shortcuts/share-shortcuts-apdf01f8c054/ios)
- Apple: [Open and create a shortcut using a URL scheme](https://support.apple.com/guide/shortcuts/open-create-and-run-a-shortcut-apda283236d7/ios)
- Apple: [Run a shortcut using a URL scheme](https://support.apple.com/guide/shortcuts/run-a-shortcut-from-a-url-apd624386f42/ios)
- [Shortcuts file format documentation](https://zachary7829.github.io/blog/shortcuts/fileformat) (signed vs unsigned, `api/records` endpoint)
- [Hacking CloudKit — Detectify Labs](https://labs.detectify.com/writeups/hacking-cloudkit-how-i-accidentally-deleted-your-apple-shortcuts/) (the sharing backend is plain CloudKit)
- [MacRumors: older iCloud shortcut links stopped working (March 2021)](https://www.macrumors.com/2021/03/24/older-shortcut-sharing-links-stopped-working/)
- [one sec: current Shortcuts setup](https://one-sec.app/setup/) and [pre-iOS-17 legacy setup](https://tutorials.one-sec.app/setup-ios-legacy)
- In-repo: docs 0011, 0013, 0014, 0031, 0032, 0059 (see Current State)

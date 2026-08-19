# Renaming To Impulse Mirror

## Problem Statement

The project is called **Attention Mirror** everywhere — and the README has
said "working title" since the first commit. The name is now to become
**Impulse Mirror**, and we own `impulsemirror.com`, so the rename can go all
the way down: not just the display name, but the bundle identifier and every
identifier that hangs off it.

The question is not *whether* to search-and-replace. It is **which of the
~600 occurrences are load-bearing**, in what order they must change, and what
breaks — on the two developers' phones, on the desk server, in CI, at Apple,
at the registrar — when they do. "Rename the app" is a cosmetic edit for a
weekend prototype; for this repo it is a cutover across **nine systems** that
each hold the old name, only some of which redirect.

## Executive Summary

- The rename is **feasible and cheap right now** because the app has **never
  shipped**: no App Store listing, no public TestFlight, no paying user, no
  synced store (0065 says sync is not on), and the launch runbook
  (`docs/LAUNCH_READINESS_RUNBOOK.md`, written 2026-08-10) has 52 of 53 boxes
  unchecked. Every constraint that makes a rename painful — published bundle
  ID, live subscriptions with permanent product IDs, a deployed CloudKit
  schema — is still ahead of us. **This is the last cheap moment.** After the
  first App Store submission, the bundle ID and the product IDs become
  permanent (Apple: the bundle ID "can't be changed after you upload your
  first build"; subscription product IDs are never reusable).
- Recommendation: a **full, single-cut rename** — display name, product name,
  Swift module/target/directory names, bundle ID base, App Group, URL scheme,
  BGTask and Keychain identifiers, StoreKit product IDs, domain, email, and
  repo name — done in **one branch, merged in one PR**, with the external
  accounts (Apple, Railway, DNS, GitHub) changed in a scripted order the same
  day. Half-renames (new display name, old bundle ID) are the worst of both
  worlds: they leave `attentionmirror` in every log line, deep link, and
  receipt forever, and they still cost the same search-and-replace later at a
  higher price.
- The one thing that does not get a search-and-replace: **history**. The 73
  explorations, the prompt versions v1–v10, and the frozen `SchemaV1`/`V2`
  stay as written. History says "Attention Mirror" because that was its name.
  Only the current prompt moves, as a new `review-prompt-v11.txt` whose single
  diff from v10 is the name — the lab's goldens pin v10's text verbatim.
- The new identifiers, following the repo's own convention (reverse-DNS of
  the domain, `.app` tail, extensions hang off the base):

  | Today | After |
  |---|---|
  | `app.attentionmirror.app` | `com.impulsemirror.app` |
  | `app.attentionmirror.app.Share` / `.WebExtension` | `com.impulsemirror.app.Share` / `.WebExtension` |
  | `group.app.attentionmirror` | `group.com.impulsemirror` |
  | `attentionmirror://` | `impulsemirror://` |
  | `app.attentionmirror.review.weekly.{processing,refresh}` | `com.impulsemirror.review.weekly.{processing,refresh}` |
  | `app.attentionmirror.review` (Keychain service) | `com.impulsemirror.review` |
  | `app.attentionmirror.app.pro.{monthly,yearly}` | `com.impulsemirror.app.pro.{monthly,yearly}` |
  | `iCloud.app.attentionmirror` (reserved, not created — 0065) | `iCloud.com.impulsemirror` |
  | `https://attentionmirror.app`, `hello@attentionmirror.app` | `https://impulsemirror.com`, `hello@impulsemirror.com` |
  | `crs48/attention-mirror` | `crs48/impulse-mirror` |

- Cost on existing installs: a new bundle ID **is a new app** to iOS and
  macOS. The two developer devices lose their local store, weekly-review
  JSONs, keychain-held desk keys, and every Shortcuts automation pinned to the
  old intent. Both devs re-add their targets and re-create their automations.
  There is no import path and building one for two people is not worth it.

## Current State In The Repository

### Where the name lives, by kind

Counted over tracked files, excluding `docs/explorations/`:

| Form | Files | Occurrences | Load-bearing? |
|---|---|---|---|
| `AttentionMirror` (targets, module, dirs, schemes) | 75 | 256 | Yes — build identity |
| `Attention Mirror` (display name, UI copy, comments) | 61 | 111 | Display only |
| `attentionmirror` (bundle/group/scheme/domain) | 33 | 89 | Yes — runtime identity |
| `attention-mirror` (repo, Railway, Sentry, filenames) | 31 | 56 | Mixed |
| `app.attentionmirror` (prefix of every identifier) | 22 | 63 | Yes |
| `attentionmirror.app` (domain + Ananta's `com.` bundle) | 25 | 67 | Yes |
| `attentionmirror://` (deep-link scheme) | 5 | 5 | Yes — web extension builds it |

Plus **~250 paths** under `AttentionMirror/`, `AttentionMirrorMac/`,
`AttentionMirrorTests/`, `AttentionMirrorShare/`, `AttentionMirrorWebExt/`,
and three icon/image files at the root (`attention-mirror.icon`,
`attention-mirror.jpg`, `attention-mirror-mask.jpg`,
`attention-mirror-iOS-Default-1024x1024@1x.png`).

### The identifier graph

Everything descends from two xcconfig values and one `project.yml` literal:

```mermaid
flowchart TD
    X["Signing.xcconfig<br/>BUNDLE_ID_BASE = app.attentionmirror.app<br/>APP_GROUP_ID = group.app.attentionmirror"]
    P["project.yml<br/>bundleIdPrefix: app.attentionmirror<br/>CFBundleDisplayName: Attention Mirror<br/>CFBundleURLSchemes: attentionmirror<br/>BGTaskSchedulerPermittedIdentifiers"]
    G["scripts/gen.sh → *.entitlements"]
    X --> G
    X --> BID["PRODUCT_BUNDLE_IDENTIFIER<br/>app, .tests, .Share, .WebExtension"]
    X --> AG["AppGroup.swift fallback literal<br/>Share + WebExt entitlements"]
    BID --> LOG["Log.swift subsystem<br/>(Bundle.main.bundleIdentifier)"]
    BID --> MAC["MacExtensionMessenger<br/>bundleId + .WebExtension"]
    BID --> ASC["App Store Connect record<br/>App IDs (3) under K35FK5NBZB"]
    BID --> DESK["desk: BUNDLE_ID env<br/>receipt verification (server/src)"]
    P --> BG["BackgroundReviewTask.swift<br/>processingId / refreshId<br/>(must equal plist list)"]
    P --> URL["attentionmirror://reflect<br/>content.js · DeepLinkRouter · WebContractTests"]
    ENT["Entitlement.swift<br/>monthlyProductId / yearlyProductId"] --> STORE["Products.storekit<br/>server PRODUCT_IDS<br/>verify-paid-loop.sh · harness.sh"]
    ENT --> ASCP["ASC subscription products<br/>(not yet created — runbook Step 3)"]
    KC["KeychainItem.swift<br/>service app.attentionmirror.review"]
    LEGAL["Legal.swift<br/>attentionmirror.app/{terms,privacy}"] --> SITE["site/: CNAME, astro.config, privacy.md, terms.md<br/>deploy-site.yml → GitHub Pages"]
    SITE --> DNS["registrar DNS for attentionmirror.app"]
    HOSTS["ProvisionedKey.swift · ResearchContribution.swift<br/>attention-mirror-{production,corpus}.up.railway.app"]
    classDef ext fill:#fde68a,stroke:#92400e
    class ASC,ASCP,DESK,DNS,HOSTS ext
```

Yellow nodes live **outside the repo** — the accounts the code cannot change
for itself.

### Per-file inventory of the load-bearing sites

**Build identity**

- `project.yml` — `name:`, `bundleIdPrefix:`, five targets named
  `AttentionMirror*`, `CODE_SIGN_ENTITLEMENTS` paths, `info.path`s,
  `CFBundleDisplayName` ×5, `CFBundleURLName`/`CFBundleURLSchemes` ×2,
  `BGTaskSchedulerPermittedIdentifiers`, three `NS*UsageDescription` strings
  that begin "Attention Mirror …", `storeKitConfiguration`, `testPlans` path.
- `Signing.xcconfig` — `BUNDLE_ID_BASE`, `APP_GROUP_ID`, comments.
  `Signing.local.xcconfig.example` — Ananta's `com.attentionmirror.app` and
  `group.com.attentionmirror.app`. Hers are registered under **her** team
  and are not ours to rename; see Risks.
- `AttentionMirror.xctestplan` — container path and test-target name.
- `.gitignore` — six generated-file paths by directory name.
- `scripts/gen.sh` — entitlement template paths (by directory), hook install.
- `.githooks/pre-commit:57–71` — the path regex and `-scheme AttentionMirror`.
- `.github/workflows/app-ci.yml`, `clean-build.yml`, `review-canary.yml`,
  `weekly-review-e2e.yml` — path filters and `-project`/`-scheme`/
  `-only-testing:AttentionMirrorTests/…` arguments.
- 36 test files: `@testable import AttentionMirror`.

**Runtime identity** (the values an installed app is keyed on)

- `AttentionMirror/Web/AppGroup.swift:20` — fallback `group.app.attentionmirror`.
- `AttentionMirror/Core/Log.swift:19` — fallback subsystem `app.attentionmirror.app`.
- `AttentionMirror/Review/BackgroundReviewTask.swift:24-25` — the two BG task
  ids; must stay byte-equal to `project.yml:242-243` or `submit()` throws.
- `AttentionMirror/Review/KeychainItem.swift:9` — service
  `app.attentionmirror.review`. New service = a fresh keychain; the desk key
  is re-provisioned on next launch.
- `AttentionMirror/Review/Entitlement.swift:31-32` — product ids, mirrored in
  `AttentionMirror/Testing/Products.storekit`, `Testing/README.md`,
  `scripts/lib/harness.sh:162-163`, `scripts/verify-paid-loop.sh:103-104`,
  `server/.env.example`, `server/test/{apple-certs,desk,env}.test.ts`.
- `AttentionMirrorMac/MacExtensionMessenger.swift:15` — bundle id + `.WebExtension`.
- `AttentionMirrorMac/Info.plist:27` — a **committed** plist (the iOS one is
  generated) carrying `CFBundleURLName app.attentionmirror.app` and display
  name.
- `AttentionMirrorWebExt/Resources/content.js:107` — builds
  `attentionmirror://reflect?…`; `WebContractTests.swift:53` pins it;
  `manifest.json` name/default_title; `background.js`, `popup.js` copy.
  Parked (0066) but still compiled by the Mac twin's sources — it renames
  with everything else, and the test keeps pinning the new scheme.

**Network identity**

- `AttentionMirror/Core/Legal.swift:15-17` — site/terms/privacy URLs (0069
  made this the one place; the rename proves the point).
- `AttentionMirror/Settings/SettingsView.swift:138-139` — `hello@attentionmirror.app`.
- `AttentionMirror/Review/OpenRouterClient.swift:62` — `X-Title` (and the
  `HTTP-Referer` 0069 pointed at the domain).
- `AttentionMirror/Review/ProvisionedKey.swift:46` and
  `Core/ResearchContribution.swift:50` — Railway generated hostnames
  `attention-mirror-production` / `attention-mirror-corpus`. These are
  **names of Railway services**, not of the app; see Options.
- `scripts/upload-dsyms.sh:49` — `SENTRY_ORG` default `attention-mirror`.
- `server/src/index.ts:75` — alert prefix `[attention-mirror desk]`;
  `server/package.json`, `lab/package.json`, `site/package.json` names.
- `lab/src/core/openrouter.ts:90-91` — referer `crs48.github.io/attention-mirror/`
  and `X-Title`.

**Site and legal**

- `site/public/CNAME` = `attentionmirror.app`; `site/astro.config.mjs:11`;
  `Hero.astro`, `HowItWorks.astro`, `BuiltInTheOpen.astro`, `Faq.tsx`,
  `Base.astro`, `Legal.astro`, `privacy.md`, `terms.md` (the last two are the
  legal documents App Review reads; the name there must match the listing).
- `.github/ISSUE_TEMPLATE/config.yml` — two `github.com/crs48/attention-mirror/…` links.

**User-visible copy in the app** (display only, but must all move together)

`QuickReflectionView.swift:269,289` (the title and the VoiceOver label),
`SettingsView.swift:63,146` ("Pause Attention Mirror", the footer),
`SubscriptionSettings.swift:96` and `PaywallView.swift:154` ("Attention Mirror
Pro"), `ReflectBeforeOpeningIntent.swift:65,67` (the Shortcuts parameter
summary the user reads in the automation editor), `SafariSetupView.swift`,
`BugReport.swift:103` + `FailureLogTests.swift:173` ("Attention Mirror
diagnostics" — the test pins it), `PrivacyInfo.xcprivacy` comment,
`MirrorMark.swift` doc comment, `InterceptionPause.swift`, `TargetsListView`,
`TrackedSitesView`, `PauseOptionsSheet`, the Mac `MacApp.swift`,
`ReflectionPanel.swift`, `MacAppPicker.swift`.

**The prompt**

`AttentionMirror/Review/Prompts/review-prompt-v10.txt:1` opens "You write the
weekly review for Attention Mirror, an app that …". `lab/goldens/request-body.json`
embeds v10 verbatim and `lab/e2e/bench.spec.ts:35-39` asserts the lab read
the live file. `project.yml:178-191` excludes v1–v9 from Release and
`scripts/gen.sh` refuses to generate if that list and `ReviewPrompt.current`
disagree.

**Filenames that carry the name**

`ReflectionsExport.swift:31` (`attention-mirror-export.json`, DEBUG-only
export), `BugReport.swift:98,117` (`attention-mirror-diagnostics.txt`, the
share-sheet attachment a user sends us), `webext-build/build.mjs` zip name.

### What is *not* in the repo

| System | Holds | Redirects? |
|---|---|---|
| Apple Developer → Identifiers | App IDs `app.attentionmirror.app`, `.Share`, `.WebExtension`; App Group `group.app.attentionmirror` | No — register new ones; old ones can be deleted once no profile uses them |
| App Store Connect | App record "Attention Mirror" (exists: runbook Step 2 tells you to click it; a build was uploaded and rejected at validation 2026-07-31, `bd955f4`) | **No.** If any build is attached, the bundle ID is frozen → new app record |
| Railway | Project/services named `attention-mirror-*`; env `BUNDLE_ID`, `PRODUCT_ID(S)`; generated `*.up.railway.app` hostnames | Service rename does not change an already-generated domain; env vars are ours to edit |
| Registrar / DNS | `attentionmirror.app` (live, 0069), `impulsemirror.com` (owned, unused) | Only if we set up forwarding |
| GitHub | repo `crs48/attention-mirror`, Pages custom domain, self-hosted runner registration, repo Variables (`PUBLIC_PLAUSIBLE_DOMAIN`) | Repo rename: **yes** for git/web/API; self-hosted runner keeps working; custom-domain Pages setting must be re-entered |
| Sentry / TelemetryDeck / Plausible / OpenRouter | org slug `attention-mirror`, app names, key names | Cosmetic; rename at leisure (Sentry slug rename affects `SENTRY_ORG` default only) |
| Dev Macs | `~/Code/attention-mirror`, worktrees under `.claude/worktrees/`, the runner's `_work/attention-mirror/` checkout, Claude memory `chris-signing-identity` (says prefix `app.attentionmirror`) | Local; update by hand |
| Two iPhones, two Macs | Installed app, SwiftData store, `WeeklyReviews/` JSONs, keychain, Shortcuts automations | **No** — new bundle id is a new app |

## External Research

- **Bundle ID is frozen at first upload.** Apple's App Store Connect help:
  the bundle ID "can't be changed after you upload your first build"; the
  field greys out and the only route is a new app record with the new ID
  ([Apple: Edit app bundle information](https://developer.apple.com/help/app-store-connect/create-an-app-record/edit-app-bundle-information/),
  [PTKD: change bundle ID after review?](https://ptkd.com/journal/can-i-change-my-bundle-id-after-the-app-is-in-review)).
  A bundle ID that has ever been used with TestFlight or the store is not
  reusable even across accounts
  ([forum thread 821955](https://developer.apple.com/forums/thread/821955)) —
  which is why `app.attentionmirror.app` should be treated as burned, not
  parked, once we leave it.
- **Subscription product IDs are permanent and never reusable** — the runbook
  already says so (`LAUNCH_READINESS_RUNBOOK.md:268`). They are not created
  yet (Step 3 is unchecked), so renaming them today costs nothing; after
  Step 3 it costs a second set of products and a migration of subscribers.
- **GitHub repo rename** redirects clones, fetches, pushes, and web links, and
  self-hosted runners keep working; only actions *hosted in* the renamed repo
  break, and we host none
  ([GitHub docs: renaming a repository](https://docs.github.com/en/repositories/creating-and-managing-repositories/renaming-a-repository)).
  The runner's `_work/attention-mirror/attention-mirror` directory will be
  stale but harmless; a re-clone happens on the next job under the new name.
- **Name collision check.** No app called "Impulse Mirror" on either store
  as of this writing. The crowded neighbour is **"Impulse – Brain Training"**
  (Gen.Tech, 100M+ installs, App Store id 1451295827) — a different category,
  but the word "Impulse" alone is taken in users' minds. The two-word name is
  fine; do not shorten it to "Impulse" anywhere (icon text, Shortcuts
  summary, subtitle)
  ([App Store listing](https://apps.apple.com/us/app/impulse-brain-training/id1451295827)).
- **Shortcuts automations and App Intents** are bound to the bundle ID. An
  automation whose action is `ReflectBeforeOpeningIntent` from
  `app.attentionmirror.app` shows the action as missing once that app is
  gone; there is no migration API. This is the repo's own 0031 design
  (`ReflectBeforeOpeningIntent.swift:118` — no `AppShortcutsProvider`, so the
  automation is the only binding).

## Key Findings

1. **There is exactly one cheap window, and we are in it.** Nothing
   user-facing has shipped, the ASC products do not exist, sync is off, and
   the CloudKit container was deliberately never created (0065). Every
   "permanent" identifier is still a string in a file.
2. **The repo is already structured for this.** 0036 put the bundle base and
   App Group behind two xcconfig keys; 0069 put the domain behind
   `Legal.swift`; 0065 named the future iCloud container in one place
   (`CLAUDE.md`, `gen.sh` comments). The rename is mostly *mechanical* because
   prior explorations made it so. The exceptions — the BG task ids, Keychain
   service, product ids, the Mac's committed `Info.plist`, the web
   extension's JS — are each a literal that must be edited by hand and each
   has a test or a plist it must agree with.
3. **The Swift module rename is the noisy part, not the risky part.** `git mv`
   of five directories, the target names in `project.yml`, 36
   `@testable import` lines, the scheme names in six CI/hook files, the test
   plan, and `.gitignore`. Git's rename detection keeps blame intact; the
   60 snapshot PNGs do not contain the name (none render a title) and should
   not need re-recording — verify, don't assume.
4. **The ASC record may already be frozen.** `bd955f4` ("the three things App
   Store validation rejected") proves an upload was *attempted* on
   2026-07-31. If validation rejected it, no build is attached and the bundle
   ID field is still editable; if a later upload went through, it is not.
   Look before planning — it decides between "edit the record" and "create
   a new record and delete the old". Either way the runbook's Step 2
   (`APP_APPLE_ID`) must be redone, because a new record has a new Apple ID.
5. **The desk must change in lockstep with the binary, not before and not
   after.** `BUNDLE_ID` and `PRODUCT_IDS` on Railway decide which receipts
   the desk accepts. Only unreleased Debug/TestFlight builds exist, so the
   lockstep is easy: change the env the same hour as the merge. The
   verify-paid-loop harness (`scripts/verify-paid-loop.sh`) proves the new
   ids end-to-end in CI.
6. **Railway hostnames are service names, not app names.** Renaming the
   Railway services would not move `attention-mirror-production.up.railway.app`
   (generated domains persist), and the app hardcodes those hosts. The
   durable fix is a custom domain — `desk.impulsemirror.com`,
   `corpus.impulsemirror.com` — pointed at the services, with the app
   switched to those. That decouples hostnames from hosting provider *and*
   from the app's name, for good. Optional for the rename itself; recommended
   because we are touching those two lines anyway.
7. **Ananta's identifiers are not ours to rename.** `com.attentionmirror.app`
   and `group.com.attentionmirror.app` are registered under her team; the
   example file exists so her build reproduces them. After the rename her
   override keeps working unchanged — the xcconfig mechanism is exactly the
   seam that lets the ship identity move without touching hers. Update the
   *comments* in `Signing.local.xcconfig.example` and README, not her values.
8. **History is not a bug.** 73 explorations, `NAME_IDEAS.md` (which lists
   "Attention Mirror" first and never "Impulse"), prompts v1–v10, frozen
   `SchemaV1`/`V2`, and commit messages all say Attention Mirror. A global
   replace across `docs/explorations/` would rewrite what decisions were
   made under which name and break every `docs/explorations/00NN` cross-
   reference by path if filenames moved. Leave them; add a one-line note at
   the top of `docs/explorations/README`-equivalent (or this doc) that
   "Attention Mirror" in docs ≤ 0073 means this app.

## Options And Tradeoffs

### A. Display name only

Change `CFBundleDisplayName`, UI copy, site, domain. Keep
`app.attentionmirror.app` and everything derived from it.

- + Zero breakage on installed devices; no Apple re-registration; one
  afternoon.
- − `attentionmirror` in every log subsystem, deep link, receipt, keychain
  item, and Railway env **forever** — and in the App Store's "bundle ID"
  field that third parties (MDM, analytics, App Store scrapers) see. The
  cheap window closes at first upload and the half-rename becomes permanent.
- − Two names for one thing is exactly the confusion this repo's docs fight
  ("honest names", 0054).

### B. Full rename, single cut (recommended)

Everything in the table in the summary, one branch, one PR, accounts
switched the same day.

- + One honest name everywhere; the cheap window is used.
- + Each external step is reversible until the first *new* upload.
- − Two devices × two developers lose local data and automations. Accepted:
  the data is prototype data and the automations take five minutes each.
- − ~300 file renames and ~500 edits in one PR; review is by diff stat and
  by the validation checklist, not line by line.

### C. Phased: names now, identifiers at submission

Do A now; do the identifier half as the first step of the launch runbook.

- + Spreads the work.
- − The second phase is the same PR as B minus the copy, *plus* whatever new
  literals accrue in between, *plus* the risk that someone uploads a build
  first and freezes the bundle ID. Deferred cost, same size, more risk.

### D. New bundle ID but keep the Swift module/directory names

Rename identifiers and copy; leave `AttentionMirror/` directories, targets,
schemes, and `@testable import` alone.

- + Smallest diff; CI and hooks untouched.
- − The first thing any new collaborator sees is a tree named after the
  old app. Every future doc says "AttentionMirror/Review/…" for Impulse
  Mirror. The module name leaks into `$(PRODUCT_MODULE_NAME)` (the
  extension principal classes) and crash symbolication. Not permanent, but
  the longer it waits the more docs cite the old paths.

### Bundle-ID spelling

| Candidate | For | Against |
|---|---|---|
| `com.impulsemirror.app` | Same shape as today's (`<reverse-domain>.app`); extensions `.Share`/`.WebExtension` read naturally; matches Ananta's pattern | Slight `.app` redundancy |
| `com.impulsemirror` | Shortest | `com.impulsemirror.Share` reads like an org-level id; breaks the "full id, not a prefix" comment in `Signing.xcconfig` that `gen.sh` enforces |
| `com.impulsemirror.ios` | Platform-explicit | The Mac app shares the base today and nothing separates them; inventing a split now is scope creep |

`com.impulsemirror.app`. App Group `group.com.impulsemirror` (the group is
per-team and the repo's convention is `group.<base minus tail>`). iCloud
container, when it is finally created, `iCloud.com.impulsemirror` — update
the 0065 line in `CLAUDE.md`; do not create it.

### The prompt

| Option | Cost | Outcome |
|---|---|---|
| Edit v10 in place | Golden `request-body.json` and the lab e2e change; "prompt versions are immutable" is violated | Cheap, but v10's lab ratings no longer describe v10 |
| New `review-prompt-v11.txt` = v10 with the name swapped, `ReviewPrompt.current = 11`, add `review-prompt-v10.txt` to the Release exclusion list, re-record the lab golden | One file, three edits, one golden | Honest; the lab can attribute any tonal drift to v11 (there should be none — the model never echoes the app name into cards) |
| Leave v10 saying "Attention Mirror" | Nothing | The model is told it writes for an app with a different name than the one on the phone. Harmless to output; dishonest to anyone reading the prompt |

v11.

### Railway hostnames

| Option | Cost | Outcome |
|---|---|---|
| Leave `attention-mirror-*.up.railway.app` | Nothing | Old name in two Swift literals and every desk request, forever |
| Rename Railway services | Cosmetic only — generated domains persist | Dashboard is tidy; code unchanged |
| Custom domains `desk.impulsemirror.com`, `corpus.impulsemirror.com` | Two DNS CNAMEs, two Railway domain attachments, two Swift edits, cert wait | Hostname stops encoding the provider and the old name; the runbook's webhook URL (Step 4) is entered once, correctly |

Custom domains, done in the same PR since the two lines are being edited
anyway. Keep the Railway generated domains attached as well (free) so an
in-flight Debug build keeps working during DNS propagation.

## Recommendation

Option **B**, in this order. The ordering matters because the desk and Apple
are stateful and the binary is not.

```mermaid
sequenceDiagram
    autonumber
    participant Dev as Developer
    participant Apple as Apple Dev / ASC
    participant Repo as Repo (branch)
    participant DNS as Registrar / GitHub Pages
    participant Rail as Railway (desk, corpus)
    participant Phones as Dev devices

    Dev->>Apple: Look: is a build attached to the "Attention Mirror" record?
    Dev->>Apple: Register App IDs com.impulsemirror.app / .Share / .WebExtension + App Group group.com.impulsemirror
    Dev->>Apple: Edit record's bundle ID (if editable) or create "Impulse Mirror" record; note new APP_APPLE_ID
    Dev->>Repo: git mv dirs; project.yml; Signing.xcconfig; literals; copy; prompt v11; tests; CI; site
    Dev->>Repo: scripts/gen.sh → build both schemes, run unit tests + WebContractTests + FailureLogTests
    Dev->>DNS: impulsemirror.com → GitHub Pages (A/AAAA + www CNAME); desk./corpus. CNAMEs → Railway
    Dev->>Rail: attach custom domains; set BUNDLE_ID, PRODUCT_IDS, APP_APPLE_ID; redeploy
    Dev->>DNS: attentionmirror.app → 301 to impulsemirror.com (registrar forwarding)
    Dev->>Repo: merge PR; rename GitHub repo to impulse-mirror; re-enter Pages custom domain; set PUBLIC_PLAUSIBLE_DOMAIN
    Dev->>Phones: delete old app, install new, re-add targets, re-create Shortcuts automations
    Dev->>Apple: upload first TestFlight build under the new id; runbook Steps 2–4 redone against it
```

Concretely:

1. **Read Apple before touching the repo** (Finding 4). Whether the record
   is frozen decides one line of the plan and nothing else.
2. **One branch, one PR.** The diff stat will be large; the review is the
   Validation Checklist below, run top to bottom.
3. **The Swift side is `git mv` plus `sed` plus four hand edits** — the BG
   task ids, the Keychain service, the product ids, and the Mac's committed
   `Info.plist` — plus prompt v11. `$(PRODUCT_MODULE_NAME)` in the two
   `NSExtensionPrincipalClass` entries resolves itself.
4. **Do not touch `docs/explorations/0001–0073`, `NAME_IDEAS.md`, prompts
   v1–v10, or `SchemaHistory.swift`'s frozen schemas.** Add a note in
   `CLAUDE.md` that older docs say Attention Mirror.
5. **The runbook is partially invalidated.** Its Step 2 number, Step 3
   product ids, Step 4 webhook URL, and every `BUNDLE_ID=` line change.
   Edit the runbook in the same PR so it stays the document you actually
   follow.
6. **Ananta's override is untouched**; only comments around it change.
7. **Memory**: update `chris-signing-identity` to the new prefix after merge.

## Example Code

The xcconfig and `project.yml` deltas, to show how little of the identity is
hand-typed:

```xcconfig
// Signing.xcconfig — after
DEVELOPMENT_TEAM = K35FK5NBZB
// The app's FULL bundle id, not a prefix — nothing is appended to it.
BUNDLE_ID_BASE = com.impulsemirror.app
// Chris's App Group. group.com.attentionmirror.app is Ananta's — do not use it here.
APP_GROUP_ID = group.com.impulsemirror
```

```yaml
# project.yml — the hand-edited identity lines
name: ImpulseMirror
options:
  bundleIdPrefix: com.impulsemirror
targets:
  ImpulseMirror:
    settings:
      base:
        CODE_SIGN_ENTITLEMENTS: ImpulseMirror/ImpulseMirror.entitlements
    info:
      path: ImpulseMirror/Info.plist
      properties:
        CFBundleDisplayName: Impulse Mirror
        BGTaskSchedulerPermittedIdentifiers:
          - com.impulsemirror.review.weekly.processing
          - com.impulsemirror.review.weekly.refresh
        NSFaceIDUsageDescription: Impulse Mirror uses Face ID to lock your mirrors, journal, and weekly review when you turn the lock on.
        CFBundleURLTypes:
          - CFBundleURLName: com.impulsemirror.app
            CFBundleURLSchemes:
              - impulsemirror
```

```swift
// BackgroundReviewTask.swift — must stay byte-equal to the plist list above
static let processingId = "com.impulsemirror.review.weekly.processing"
static let refreshId    = "com.impulsemirror.review.weekly.refresh"

// KeychainItem.swift — a new service is a fresh keychain; the desk key re-provisions
private static let service = "com.impulsemirror.review"

// Entitlement.swift — mirrored in Products.storekit, server/.env.example, harness.sh, verify-paid-loop.sh
static let monthlyProductId = "com.impulsemirror.app.pro.monthly"
static let yearlyProductId  = "com.impulsemirror.app.pro.yearly"

// Legal.swift — 0069's one place
static let site    = URL(string: "https://impulsemirror.com")!
static let terms   = URL(string: "https://impulsemirror.com/terms")!
static let privacy = URL(string: "https://impulsemirror.com/privacy")!

// ProvisionedKey.swift / ResearchContribution.swift — custom domains, not provider hostnames
return URL(string: "https://desk.impulsemirror.com")!
return URL(string: "https://corpus.impulsemirror.com")!
```

The mechanical sweep, for the implementer (run from the repo root, review the
diff before committing; `docs/explorations` and the frozen prompts are
excluded on purpose):

```bash
git mv AttentionMirror ImpulseMirror
git mv AttentionMirrorMac ImpulseMirrorMac
git mv AttentionMirrorTests ImpulseMirrorTests
git mv AttentionMirrorShare ImpulseMirrorShare
git mv AttentionMirrorWebExt ImpulseMirrorWebExt
git mv AttentionMirror.xctestplan ImpulseMirror.xctestplan
git mv ImpulseMirror/App/AttentionMirrorApp.swift ImpulseMirror/App/ImpulseMirrorApp.swift
git mv ImpulseMirror/AttentionMirror.entitlements.template ImpulseMirror/ImpulseMirror.entitlements.template
git mv ImpulseMirrorMac/AttentionMirrorMac.entitlements.template ImpulseMirrorMac/ImpulseMirrorMac.entitlements.template
git mv attention-mirror.icon impulse-mirror.icon   # and the three root images

git ls-files -z \
  | grep -zv '^docs/explorations/' \
  | grep -zv 'Review/Prompts/review-prompt-v\(1\|2\|3\|4\|5\|6\|7\|8\|9\|10\)\.txt$' \
  | grep -zv 'lab/goldens/' \
  | xargs -0 perl -pi -e '
      s/AttentionMirror/ImpulseMirror/g;
      s/Attention Mirror/Impulse Mirror/g;
      s/app\.attentionmirror\.app/com.impulsemirror.app/g;
      s/group\.app\.attentionmirror/group.com.impulsemirror/g;
      s/app\.attentionmirror\b/com.impulsemirror/g;
      s/attentionmirror:\/\//impulsemirror:\/\//g;
      s/attentionmirror\.app/impulsemirror.com/g;
      s/attention-mirror/impulse-mirror/g;
    '
```

Then hand-check the three places the sweep is **wrong**: Ananta's
`com.attentionmirror.app` / `group.com.attentionmirror.app` in
`Signing.local.xcconfig.example`, `Signing.xcconfig`, and `README.md` (the
`attentionmirror\.app` rule will have rewritten them — revert those), the
`SchemaHistory.swift` doc comments that *describe* old eras, and the Railway
hostnames (the sweep turns `attention-mirror-production.up.railway.app` into a
host that does not exist — replace with the custom domains).

## Risks And Open Questions

- **Is the ASC record frozen?** Unknown until someone logs in. If a build is
  attached: new record, new SKU, new `APP_APPLE_ID`, and the name "Attention
  Mirror" stays reserved on our account until the old record is deleted
  (delete it — a reserved-but-empty name is clutter). The app name "Impulse
  Mirror" must be free on the store at record-creation time; the web search
  found no collision, but the only authoritative check is the ASC form.
- **The `.app` tail on the old record's name.** If the record is editable,
  Apple also lets the *name* change freely before release; if not, the
  old record is abandoned. Neither path changes the repo work.
- **Ananta's identity.** Her override is unaffected, but her *devices* have
  the old-named Debug app installed and her `Signing.local.xcconfig` is
  fine as-is. Tell her before merge: she does nothing except pull, run
  `scripts/gen.sh`, reinstall, and re-create her automations. Her App Group
  `group.com.attentionmirror.app` keeps its misleading name; registering a
  new one under her team is her call, not a blocker.
- **Trademark.** "Impulse" alone is a heavily-used app name; "Impulse Mirror"
  is distinct but a 30-minute USPTO/TESS and EUIPO check before the domain
  goes live is cheap insurance. Not done in this exploration.
- **Email.** `hello@impulsemirror.com` needs a mailbox or forward *before*
  the site and Settings point at it — App Review follows the support link.
- **Old domain.** Keep `attentionmirror.app` registered for at least a year
  and forward it; the 0069 site links and any printed material point there.
  GitHub Pages serves one custom domain per site, so the forward is
  registrar- or Cloudflare-level.
- **Sentry.** Renaming the org slug breaks `SENTRY_ORG`'s default and any
  saved `~/.sentryclirc`; a new *project* under the same org is simpler.
  Either way the DSN in `Signing.local.xcconfig` is unchanged unless the
  project changes. Decide at rename time; not blocking.
- **Snapshot goldens.** Claimed unaffected (no component renders the name);
  the validation checklist proves it by running them rather than trusting
  this sentence.
- **The self-hosted runner** keeps its registration across a repo rename;
  its `_work/attention-mirror/` checkout goes stale. If the first post-rename
  job misbehaves, `gh api repos/{owner}/{repo}/actions/runners` then a
  re-clone; do not re-register blindly.
- **`HarnessWidget/`** appears in `.gitignore` and the pre-commit regex but
  no such directory exists — a pre-existing remnant the sweep will
  faithfully preserve. Leave it or delete it; not this doc's call.
- **Worktrees and local clones**: `~/Code/attention-mirror` and the
  `.claude/worktrees/*` under it will keep working (git redirects); rename
  the directory when convenient, and update the `xnet-explorations-cross-repo`-
  style memory paths if any point at it.

## Implementation Checklist

### Before the branch (accounts, read-only)

- [ ] ASC → Apps → Attention Mirror: is a build attached? Note the answer and the current Apple ID.
- [ ] Apple Developer → Identifiers: register App IDs `com.impulsemirror.app`, `com.impulsemirror.app.Share`, `com.impulsemirror.app.WebExtension` (same capabilities as today's: App Groups; no HealthKit, no iCloud) and App Group `group.com.impulsemirror`.
- [ ] ASC: edit the record's bundle ID + name to Impulse Mirror if editable; else create the "Impulse Mirror" record (SKU `impulsemirror-ios`), note the new Apple ID, leave the old record for deletion after first new upload.
- [ ] Confirm "Impulse Mirror" is accepted as the App Store name in that form.
- [ ] Mailbox or forward for `hello@impulsemirror.com`.

### The branch

- [x] `git mv` the five directories, the test plan, `AttentionMirrorApp.swift`, the two entitlement templates, the four root image/icon files.
- [x] `project.yml`: `name`, `bundleIdPrefix`, target names, paths, display names ×5, usage strings ×5, URL types ×2, BG task ids, `storeKitConfiguration`, `testPlans`, comments that name targets.
- [x] `Signing.xcconfig`: `BUNDLE_ID_BASE`, `APP_GROUP_ID`, comments. `Signing.local.xcconfig.example` and README: comments only — Ananta's values stay.
- [x] `.gitignore`, `scripts/gen.sh` comments/paths, `.githooks/pre-commit` regex + scheme, `AttentionMirror.xctestplan` contents.
- [x] CI: `app-ci.yml`, `clean-build.yml`, `review-canary.yml`, `weekly-review-e2e.yml` path filters, `-scheme`, `-project`, `-only-testing:` names; `deploy-site.yml` comment.
- [x] Swift literals: `AppGroup.swift`, `Log.swift`, `BackgroundReviewTask.swift`, `KeychainItem.swift`, `Entitlement.swift`, `MacExtensionMessenger.swift`, `Legal.swift`, `SettingsView.swift` mailto, `OpenRouterClient.swift` `X-Title`/referer, `ReflectionsExport.swift` + `BugReport.swift` filenames. (`ProvisionedKey.swift` + `ResearchContribution.swift` keep the Railway-generated hosts until the custom domains exist — see cutover day; switching them first would point every Debug build and the review canary at a host that does not resolve.)
- [x] `AttentionMirrorMac/Info.plist` (committed): URL name, display name.
- [x] 36 × `@testable import ImpulseMirror`; `FailureLogTests.swift:173`, `WebContractTests.swift:53` expectations.
- [x] UI copy: `QuickReflectionView`, `SettingsView` ×2, `SubscriptionSettings`, `PaywallView`, `ReflectBeforeOpeningIntent` summaries, `SafariSetupView`, `BugReport`, `InterceptionPause`, `TargetsListView`, `TrackedSitesView`, `PauseOptionsSheet`, `MacApp`, `ReflectionPanel`, `MacAppPicker`, `MirrorMark` comment, `PrivacyInfo.xcprivacy` comment.
- [x] Web extension: `manifest.json` name/default_title, `content.js` scheme + button + overlay element name, `background.js`, `popup.js`; `scripts/webext-build/build.mjs` zip name.
- [x] Prompt: add `review-prompt-v11.txt` (v10 with the name swapped), `ReviewPrompt.current = 11`, add `review-prompt-v10.txt` to both `EXCLUDED_SOURCE_FILE_NAMES` lists in `project.yml`, re-record `lab/goldens/request-body.json`; `lab/src/App.tsx:53` and `Rail.tsx:210` prompt paths → `ImpulseMirror/Review/Prompts/`.
- [x] StoreKit: `Products.storekit` product ids + display names ("Impulse Mirror Pro"), `Testing/README.md`.
- [x] Server: `.env.example`, `README.md`, `src/index.ts` alert prefix, `package.json` name, `test/{apple-certs,desk,env}.test.ts` ids. Scripts: `lib/harness.sh`, `verify-paid-loop.sh`, `upload-dsyms.sh` `SENTRY_ORG` default (decide Sentry first), `check-schemes.py` docstring.
- [x] Lab: `package.json` name, `openrouter.ts` referer/title, `WrappedDeck.tsx`, `README.md`.
- [x] Site: `CNAME` → `impulsemirror.com`, `astro.config.mjs` site, `package.json`, `Hero`/`HowItWorks`/`BuiltInTheOpen`/`Faq`/`Base`/`Legal`, `privacy.md`, `terms.md` (name + email).
- [x] Docs: `README.md` (drop "Working title"), `CLAUDE.md` (iCloud container line, parked-feature target names, a note that docs ≤ 0073 say Attention Mirror), `LAUNCH_READINESS_RUNBOOK.md` (ids, URLs, Step 2/3/4), `WEEKLY_REVIEW_RUNBOOK.md` (BG task ids, subsystem), `REVIEW_LAB.md`, `RESEARCH_METHODOLOGY.md`, `Testing/README.md`, `server/README.md`, `.github/ISSUE_TEMPLATE/config.yml` links.
- [x] Revert the sweep's false positives (Ananta's ids; Railway hostnames back to `attention-mirror-*.up.railway.app`; the Sentry org slug default in `upload-dsyms.sh`, an external id that moves only when the org is renamed). `SchemaHistory.swift` turned out to carry no name at all.
- [x] `scripts/gen.sh`; build `ImpulseMirror` and `ImpulseMirrorMac`; run the unit tests and `ComponentSnapshotTests`.
- [ ] Update memory `chris-signing-identity` (prefix `com.impulsemirror`).

### Cutover day (accounts, write)

- [ ] DNS: `impulsemirror.com` apex A/AAAA → GitHub Pages, `www` CNAME; `desk`, `corpus` CNAMEs → Railway.
- [ ] Railway: attach `desk.impulsemirror.com` and `corpus.impulsemirror.com`, then point `ProvisionedKey.swift` / `ResearchContribution.swift` (and the runbook's Step 4 webhook URL) at them in a follow-up commit; set `BUNDLE_ID=com.impulsemirror.app`, `PRODUCT_IDS=com.impulsemirror.app.pro.monthly,com.impulsemirror.app.pro.yearly`, `APP_APPLE_ID=<new>`; redeploy; boot log clean. Rename project/services cosmetically.
- [ ] Merge the PR. Rename GitHub repo → `impulse-mirror`; Settings → Pages → custom domain `impulsemirror.com`, Enforce HTTPS; repo Variable `PUBLIC_PLAUSIBLE_DOMAIN=impulsemirror.com`; Plausible site added.
- [ ] Registrar: forward `attentionmirror.app` → `https://impulsemirror.com` (keep the registration).
- [ ] Sentry/TelemetryDeck/OpenRouter: rename or re-create per the decision; update `Signing.local.xcconfig` DSN if the project changed.
- [ ] Both devs: delete old app on iPhone + Mac, `scripts/gen.sh`, install, re-add targets, re-create Shortcuts automations, confirm "✓ working".
- [ ] First TestFlight upload under `com.impulsemirror.app`; then delete the old ASC record and the three old App IDs + old App Group.
- [ ] Rename local clones (`~/Code/impulse-mirror`), let the runner re-clone on its next job.

## Validation Checklist

- [x] `git grep -n -i 'attention.\?mirror' -- . ':!docs/explorations' ':!*/Prompts/review-prompt-v[1-9].txt' ':!*/Prompts/review-prompt-v10.txt' ':!lab/goldens'` returns only Ananta's two ids, the Railway hostnames, the Sentry org slug, the local Postgres DB name `attention_mirror`, `NAME_IDEAS.md`, and the passages in `CLAUDE.md`/README/runbook/ReviewPrompt that *describe* the old name.
- [x] `scripts/gen.sh` prints `BUNDLE_ID_BASE = com.impulsemirror.app` / `APP_GROUP_ID = group.com.impulsemirror`; rendered entitlements contain the new group; both schemes build Debug; `xcodebuild test` green including `WebContractTests`, `FailureLogTests`, `ComponentSnapshotTests` (no re-record needed — if any PNG diffs, find out why before re-recording).
- [x] `scripts/verify-paid-loop.sh` green with the new bundle/product ids; `server` vitest green.
- [ ] On device: `log stream --predicate 'subsystem BEGINSWITH "com.impulsemirror"'` shows the app; Settings → Developer shows the build stamp; the weekly BG task schedules without `notPermitted` (`WEEKLY_REVIEW_RUNBOOK.md` lldb recipe with the new id).
- [ ] Shortcuts automation editor shows "Reflect in Impulse Mirror before opening …"; an intercept fires end to end on iPhone and Mac.
- [ ] Settings → Subscription paywall loads both products from the local `.storekit`; `SubscriptionSettings` reads "Impulse Mirror Pro — …".
- [ ] `https://impulsemirror.com`, `/terms`, `/privacy` serve over HTTPS with the new name and email; `https://attentionmirror.app` 301s; `mailto:hello@impulsemirror.com` lands somewhere.
- [ ] `curl https://desk.impulsemirror.com/healthz` and `corpus.…/healthz` 200; desk boot log shows the new `BUNDLE_ID`; a Debug-build pilot-key mint succeeds against the custom domain.
- [ ] CI: `app-ci.yml` test + build-mac jobs green on the self-hosted runner under the renamed repo; `clean-build.yml` dispatched once by hand and green; `deploy-site.yml` published to the new domain.
- [x] Lab e2e `prompts and fixtures come from the repo, live` passes reading v11; golden `request-body.json` diff is the one sentence.
- [ ] TestFlight processes the first `com.impulsemirror.app` build without ITMS errors; ASC record shows the new bundle ID; old record deleted.

## References

- Apple — [Edit app bundle information](https://developer.apple.com/help/app-store-connect/create-an-app-record/edit-app-bundle-information/) (bundle ID frozen after first upload)
- Apple Developer Forums — [Unable to reuse Bundle ID after TestFlight-only usage](https://developer.apple.com/forums/thread/821955)
- PTKD — [Can I change my bundle ID after the app is in review?](https://ptkd.com/journal/can-i-change-my-bundle-id-after-the-app-is-in-review)
- GitHub Docs — [Renaming a repository](https://docs.github.com/en/repositories/creating-and-managing-repositories/renaming-a-repository)
- App Store — [Impulse – Brain Training](https://apps.apple.com/us/app/impulse-brain-training/id1451295827) (the name-space neighbour)
- In-repo: `docs/explorations/0036_*` (per-developer signing seam), `0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md` (container name, sync-readiness rules), `0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md` (the parked targets that still rename), `0069_[_]_PLAN_MANAGEMENT_AND_THE_LEGAL_SURFACE_OF_A_PAID_APP.md` (the first domain move; `Legal.swift`), `0070_[_]_CI_COST_ELIMINATING_THE_MACOS_BILL.md` (the self-hosted runner), `docs/LAUNCH_READINESS_RUNBOOK.md`, `docs/NAME_IDEAS.md`

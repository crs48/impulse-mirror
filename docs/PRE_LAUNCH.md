# Pre-launch

Things that must be true, or must have been decided, before the first public
build. Seeded from [0062](explorations/0062_%5B_%5D_REQUESTING_AN_APP_WE_DO_NOT_SUPPORT.md)
and from a sweep of the repo; expected to grow.

**How this list differs from an exploration.** An exploration is a plan with a
checklist that gets checked off when its recommendations ship. This is a gate:
every unchecked box below is either a thing that breaks at launch, or a decision
that gets made by default if nobody makes it deliberately. Items move off this
list by being done or by being explicitly declined with a line saying so.

## Blockers

Verified in the repo as of August 2026. Each one is a live state, not a
suspicion.

- [ ] **`TELEMETRYDECK_APP_ID` is empty** ([`Signing.xcconfig:34`](../Signing.xcconfig)). `UsageAnalytics.send` returns before it signals *or* logs, so every funnel event — `onboarding.completed`, `target.first_added`, `review.generated` — is inert. Launching like this means the first cohort is unmeasurable and `privacy.md` §2 describes a stream that does not run.
- [ ] **`SENTRY_DSN` is empty** ([`Signing.xcconfig:33`](../Signing.xcconfig)). Same shape: `privacy.md` §1 promises crash reports we would not receive. Decide whether the app ships with crash reporting live or with §1 rewritten.
- [ ] **`PILOT_MODE` defaults to on** ([`server/src/env.ts`](../server/src/env.ts)), which leaves `/v1/pilot-key` minting OpenRouter keys with `PILOT_TOKEN` optional. The variable's own comment says to flip it "the day a purchase flow exists". Either a purchase flow exists at launch, or the pilot route is closed, or the daily cap is the only thing standing between a public app and the OpenRouter balance.
- [ ] **"Attention Mirror · prototype v0" ships in Settings** ([`SettingsView.swift:123`](../AttentionMirror/Settings/SettingsView.swift:123)). Replace with the real version string.
- [ ] **Expand the catalog: find URL schemes for the wishlist.** [0061](explorations/0061_%5Bx%5D_RAISING_THE_CATALOG_CEILING.md) took the catalog to 145 hand-verified entries and left roughly 75 apps parked as a commented wishlist inside [`SchemeRegistry`](../AttentionMirror/Core/SchemeRegistry.swift), each with the candidate scheme that was tried and failed so nobody repeats the guess. Promoting one is a three-line change once someone finds the real scheme and confirms it on a device — which is the whole job, since schemes are unpublished and `openURL` no-ops silently on a wrong one. Two things to carry: [`scripts/check-schemes.py`](../scripts/check-schemes.py) is the tool for the device pass (it found three dead schemes among the original 33), and every promoted app needs a matching `AppCode` case plus the server's `APP_CODES` CHECK ([`corpus.ts`](../server/src/corpus.ts)) or it reports as `.other` in the corpus.
- [ ] **The research corpus is not running at launch** (Ananta, August 2026), but the app still ships its consent toggle and [`privacy.md` §3](../site/src/pages/privacy.md) still describes the tally in detail. A user who opts in would get silent `contributeFailed` entries and nothing else. Pick one before launch: bring the corpus host up, hide the research toggle, or rewrite §3 to say the stream is not live yet. Same class of problem as the two empty credentials above — published copy describing a stream that does not run. (The client plumbing stays either way; it is built and tested.)
- [ ] **Onboarding is disabled and must come back.** `OnboardingFlow` has no callers; the app root drops straight onto `TargetsListView`, so a new user's first run is an empty home screen. Ananta confirms onboarding ships before launch. When it is re-enabled, check that the inherited `TrackedAppsView` request button reads right during a step whose job is one tap.
- [ ] **A contact channel that is not GitHub.** [`privacy.md:203`](../site/src/pages/privacy.md:203) and [`terms.md:44`](../site/src/pages/terms.md:44) both say "open an issue", which requires an account. That is defensible for a technical pilot and thin for a public launch, and App Store Connect needs a support URL regardless.
- [ ] **Settle the weekly review's consent posture.** The AI writer sends that week's verbatim reflections to OpenRouter. It is disclosed in `privacy.md`, but it is not behind its own opt-in the way the research tally is. Open with Chris. Whatever the answer, it should be an answer rather than the current default.

## Device passes

Things only a real device settles. The catalog item above is also device
work; it lives under Blockers because an unshipped app is a ceiling, not a
check.

- [ ] **Test app at Dynamic Type XXL** — crank text size in Settings, open "Add a mirror," scroll the full list, and confirm no row clips and the letter rail still works. Both are [0061](explorations/0061_%5Bx%5D_RAISING_THE_CATALOG_CEILING.md)'s: the screen is [`TrackedAppsView`](../AttentionMirror/Targets/TrackedAppsView.swift) and the rail is [`SectionIndexBar`](../AttentionMirror/Targets/SectionIndexBar.swift). 145 rows at XXL is a lot of reflow, and the rail's hit targets do not scale with text.

## From 0062 — requesting an app we do not support

The feature itself. Full detail, options and reasoning in
[0062](explorations/0062_%5B_%5D_REQUESTING_AN_APP_WE_DO_NOT_SUPPORT.md); this is
the launch-relevant subset.

### Ship with the feature

- [ ] `AppRequest.swift` — normalize, latch, submit. One field, 64 chars, charset-limited, no email. Points at the **production desk**, not the corpus host, which is not running at launch.
- [ ] The request button at the bottom of every list in `TrackedAppsView` — search results and the full browse list alike — pre-filled from the query when there is one. Onboarding embeds the same view, so nothing separate is needed there.
- [ ] **Aliases in the catalog.** `Entry.aliases` populated (Twitter, HBO Max, Insta, Snap, every absorbed rename) and `AppSearch` filtering and ranking on them, so searching "Twitter" finds X. Browse sorting and the letter rail stay on the name. Worth more than the request feature on its own.
- [ ] **The wishlist as data.** Promote `SchemeRegistry`'s commented wishlist to a `wishlist: [Wish]` array so a request can be answered specifically ("already on our list, no working link yet"). Never rendered as catalog rows. `check-schemes.py`'s `WANTED_RE` moves with it.
- [ ] **The arrival notice, on the home screen.** Promoted out of the follow-ups: the confirmation copy says "we will let you know on the home screen when this app is available", so shipping without it would be a false promise. Match the `appRequest.sent` latch against `SchemeRegistry.known` on launch, offer setup, drop the matched name.
- [ ] `POST /v1/app-request` on the desk: rate limiter, body cap, strict zod, CHECK constraints, `alert()` to the webhook, count in the daily summary. Migration is `0006` — 0003 through 0005 landed with 0061.
- [ ] `name` added to `REDACT_PATHS`, with a test asserting it.
- [ ] **`privacy.md` in the same PR, not after.** "The three things the app can send" becomes four, and the bold "we never receive the words you write" sentence narrows to reflections, journal entries and transcripts. The site deploys from `main` on push, and the policy's own Changes section promises the page is updated *before* the collection starts.
- [ ] Confirm the App Store privacy label is unchanged, and write the reasoning down where the next person will find it.

### Follow-ups, in order

- [ ] **A better home for request alerts.** They currently share the operations webhook with issuance alerts. The daily summary is a log line and can carry the count but never the names, so the real fix is a second webhook or a digest POST that reads the day's rows back out of the table.
- [ ] **A remote catalog (`GET /v1/catalog`).** The supply half. Nothing calls `canOpenURL`, so adding apps without an App Store release is technically open to us; `/v1/config` is the shape to copy. The caveat to handle: a remotely-added app reports as `.other` in the corpus until `AppCode` and the server CHECK both ship it.
- [ ] **Fix the share extension's App Store blind spot.** It activates on any web URL, so sharing an App Store page to Attention Mirror offers to track `apps.apple.com` as a *site*. Small, unrelated to the request feature, found while exploring it.

## Decided, not deferred

Recorded so they are not re-litigated by someone reading the gaps as oversights.

- **No optional email field at launch.** It is not one text field, it is a mailing list: an App Store privacy-label category (Contact Info, realistically Linked to You), a lawful basis and a retention policy, a real deletion path, a transactional email vendor with a signing domain, and a new abuse surface. The arrival notice covers everyone still holding the app; users who requested and then deleted are an accepted loss. Revisit with real numbers, and if it goes in, all of that goes in with it in the same PR.
- **Unsupportable requests are absorbed silently.** Some apps have no usable URL scheme and cannot complete the return leg. The sheet does not warn about it — a caveat aimed at the minority would cost a third of a three-sentence sheet read by everyone.
- **The app never learns a single *request's* outcome, but it does know about the *app*.** The confirmation is specific because the wishlist ships in the binary, not because we track anything: a name on it gets "already on our list, no working link yet". What stays unsayable is anything keyed to the submission itself, which would need a request id (an identifier the design refuses) or a name-keyed lookup that leaks our declines. So "already asked" says batches, and the wishlist line says what we know about the app.
- **The wishlist is data, never rows.** It informs the confirmation and nothing else. 0061's rule holds: a catalog entry is a promise that tapping Open opens something, so an app with no confirmed scheme does not get a row.
- **No user's request text is ever shown to another user.** Requests reach the wishlist only through human triage. Publishing them would make the app a user-generated-content app under Apple's guideline 1.2, with filtering, reporting, blocking and 24-hour takedown obligations attached.
- **The sheet says one thing.** No tracked-sites hint, even though tracking a site is a real workaround for an app with a website. It was a second subject in a sheet whose virtue is having one.
- **A typed name is the whole input, and finding the URL scheme is our job.** Schemes for getting a more precise answer — sharing an App Store page into the share extension, an in-app picker over Apple's iTunes Search API — are declined, not deferred. A typo costs us thirty seconds of judgement on a request we hand-verify anyway; precision at the user's end costs taps or a third-party dependency and buys nothing the human step does not already cover.
- **No public feature-request board.** Canny and Featurebase start around $29/seat/month, self-hosted Fider is another service to run and moderate, and all of them are public by default — which turns "which apps are missing" into a signal we cannot read without also running a comment section.
- **macOS is out of scope for the request feature.** `MacAppPicker` enumerates installed apps and has no catalog ceiling, so the row would be meaningless there.

## Where the rest of the truth lives

This file is not the only backlog and should not become it. Every exploration
carries its own unchecked implementation and validation items, and those are the
authoritative record for their own work:

```bash
grep -c '^- \[ \]' docs/explorations/*.md | grep -v ':0$' | sort -t: -k2 -rn
```

Promote an item here only when leaving it undone would hurt at launch. The ones
worth a look first are
[0059](explorations/0059_%5B_%5D_CATALOG_ONLY_APP_TRACKING.md)'s four open
grandfathering checks (an existing custom app still tracking, still firing its
automation, still in the Shortcuts App-field picker, still reaching the mirror
and export), which were left open at merge and are the place 0059's risk
actually lives.

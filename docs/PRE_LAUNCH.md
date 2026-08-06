# Pre-launch

Things that must be true, or must have been decided, before the first public
build. Seeded from [0061](explorations/0061_%5B_%5D_REQUESTING_AN_APP_WE_DO_NOT_SUPPORT.md)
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
- [ ] **The 33 catalog schemes are unverified since 0031** — 0059's one open implementation item. Since 0059 the catalog is the ceiling, so a drifted scheme is our bug with no user-side workaround. A device pass over all 33 belongs before launch rather than after.
- [ ] **Expand the catalog: find URL schemes for the wishlist.** The same device pass, applied to apps we want to *add* rather than apps already in [`SchemeRegistry.known`](../AttentionMirror/Core/SchemeRegistry.swift:40). Schemes are not published by Apple, `openURL` no-ops silently on a wrong one, and nothing in the app calls `canOpenURL` — so the only honest verification is installing the app and watching the return leg work. Two things to settle alongside it: the wishlist itself does not exist anywhere in the repo yet and should (this list, or a section of it, is a fine home), and every app added needs a matching `AppCode` case plus the server's `APP_CODES` CHECK ([`corpus.ts:19`](../server/src/corpus.ts:19)) or it reports as `.other` in the corpus. This is the supply side of [0061](explorations/0061_%5B_%5D_REQUESTING_AN_APP_WE_DO_NOT_SUPPORT.md): the request field is worth little if the catalog does not grow.
- [ ] **`LSApplicationQueriesSchemes` declares six schemes** ([`project.yml:174`](../project.yml:174)) while the catalog ships 33. Nothing currently calls `canOpenURL`, so this breaks nothing today; it is a stale declaration that will mislead the next person who reads it. Either prune it or document why it is there.
- [ ] **A contact channel that is not GitHub.** [`privacy.md:203`](../site/src/pages/privacy.md:203) and [`terms.md:44`](../site/src/pages/terms.md:44) both say "open an issue", which requires an account. That is defensible for a technical pilot and thin for a public launch, and App Store Connect needs a support URL regardless.
- [ ] **Settle the weekly review's consent posture.** The AI writer sends that week's verbatim reflections to OpenRouter. It is disclosed in `privacy.md`, but it is not behind its own opt-in the way the research tally is. Open with Chris. Whatever the answer, it should be an answer rather than the current default.

## Device passes

Things only a real device settles. The two catalog items above are also device
work; they live under Blockers because a drifted scheme is a defect, not a
check.

- [ ] **Test app at Dynamic Type XXL** — crank text size in Settings, open "Add a mirror," scroll the full list, and confirm no row clips and the letter rail still works. *Naming note for whoever picks this up: neither "Add a mirror" nor a letter rail exists in the code under those names today. The screens this most likely means are [`TrackedAppsView`](../AttentionMirror/Targets/TrackedAppsView.swift) ("Apps you track") and onboarding's `PickAppStep` ("Connect your first app"), and the nearest thing to a letter rail is [0060](explorations/0060_%5B_%5D_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md)'s sand letter-avatar chips in `AppRow`. Confirm the intent before testing, or rename the item.*

## From 0061 — requesting an app we do not support

The feature itself. Full detail, options and reasoning in
[0061](explorations/0061_%5B_%5D_REQUESTING_AN_APP_WE_DO_NOT_SUPPORT.md); this is
the launch-relevant subset.

### Ship with the feature

- [ ] `AppRequest.swift` — normalize, latch, submit. One field, 64 chars, charset-limited, no email.
- [ ] The request row in `TrackedAppsView`, and footer text (not a row) under onboarding's `PickAppStep`.
- [ ] `POST /v1/app-request` on the desk: rate limiter, body cap, strict zod, CHECK constraints, `alert()` to the webhook, count in the daily summary.
- [ ] `name` added to `REDACT_PATHS`, with a test asserting it.
- [ ] **`privacy.md` in the same PR, not after.** "The three things the app can send" becomes four, and the bold "we never receive the words you write" sentence narrows to reflections, journal entries and transcripts. The site deploys from `main` on push, and the policy's own Changes section promises the page is updated *before* the collection starts.
- [ ] Confirm the App Store privacy label is unchanged, and write the reasoning down where the next person will find it.

### Follow-ups, in order

- [ ] **The arrival notice.** On first launch after an update, match the local `appRequest.sent` latch against `SchemeRegistry.known` and tell the user their app is here. No email, no server call, no personal data. No value until a requested app has actually shipped, so it follows the first release that grants a request.
- [ ] **A better home for request alerts.** They currently share the operations webhook with issuance alerts. The daily summary is a log line and can carry the count but never the names, so the real fix is a second webhook or a digest POST that reads the day's rows back out of the table.
- [ ] **A remote catalog (`GET /v1/catalog`).** The supply half. Nothing calls `canOpenURL`, so adding apps without an App Store release is technically open to us; `/v1/config` is the shape to copy. The caveat to handle: a remotely-added app reports as `.other` in the corpus until `AppCode` and the server CHECK both ship it.
- [ ] **Fix the share extension's App Store blind spot.** It activates on any web URL, so sharing an App Store page to Attention Mirror offers to track `apps.apple.com` as a *site*. Small, unrelated to the request feature, found while exploring it.

## Decided, not deferred

Recorded so they are not re-litigated by someone reading the gaps as oversights.

- **No optional email field at launch.** It is not one text field, it is a mailing list: an App Store privacy-label category (Contact Info, realistically Linked to You), a lawful basis and a retention policy, a real deletion path, a transactional email vendor with a signing domain, and a new abuse surface. The arrival notice covers everyone still holding the app; users who requested and then deleted are an accepted loss. Revisit with real numbers, and if it goes in, all of that goes in with it in the same PR.
- **Unsupportable requests are absorbed silently.** Some apps have no usable URL scheme and cannot complete the return leg. The sheet does not warn about it — a caveat aimed at the minority would cost a third of a three-sentence sheet read by everyone.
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

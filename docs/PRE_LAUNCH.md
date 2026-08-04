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
- [ ] **The 33 catalog schemes are unverified since 0031** — 0059's one open implementation item. Since 0059 the catalog is the ceiling, so a drifted scheme is our bug with no user-side workaround. A device pass over all 33, and a decision about growing the list, belongs before launch rather than after.
- [ ] **`LSApplicationQueriesSchemes` declares six schemes** ([`project.yml:174`](../project.yml:174)) while the catalog ships 33. Nothing currently calls `canOpenURL`, so this breaks nothing today; it is a stale declaration that will mislead the next person who reads it. Either prune it or document why it is there.
- [ ] **A contact channel that is not GitHub.** [`privacy.md:203`](../site/src/pages/privacy.md:203) and [`terms.md:44`](../site/src/pages/terms.md:44) both say "open an issue", which requires an account. That is defensible for a technical pilot and thin for a public launch, and App Store Connect needs a support URL regardless.
- [ ] **Settle the weekly review's consent posture.** The AI writer sends that week's verbatim reflections to OpenRouter. It is disclosed in `privacy.md`, but it is not behind its own opt-in the way the research tally is. Open with Chris. Whatever the answer, it should be an answer rather than the current default.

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
- [ ] **Disambiguate requests, if typed names turn out to be ambiguous.** Neither of these replaces the catalog — the catalog is still the list of apps you can *track*. They replace the **typed name in the request field**, so that "which app do you mean" has an exact answer. Two paths, both from 0061: the **App Store share path** (the user hits Share on an app's App Store page and picks Attention Mirror; we receive a URL containing the exact App Store id. Standard iOS, and our share extension already exists — though today it would wrongly offer to track `apps.apple.com` as a *site*, so it needs a branch either way), or an **in-app search picker** backed by Apple's public iTunes Search API (`entity=software`, returns `trackId`/`trackName`/`bundleId`, zero free text — but it is an affiliate-program API, not a supported developer API, so it can throttle or change without notice). Neither is worth building before real requests show the problem is real.

## Decided, not deferred

Recorded so they are not re-litigated by someone reading the gaps as oversights.

- **No optional email field at launch.** It is not one text field, it is a mailing list: an App Store privacy-label category (Contact Info, realistically Linked to You), a lawful basis and a retention policy, a real deletion path, a transactional email vendor with a signing domain, and a new abuse surface. The arrival notice covers everyone still holding the app; users who requested and then deleted are an accepted loss. Revisit with real numbers, and if it goes in, all of that goes in with it in the same PR.
- **Unsupportable requests are absorbed silently.** Some apps have no usable URL scheme and cannot complete the return leg. The sheet does not warn about it — a caveat aimed at the minority would cost a third of a three-sentence sheet read by everyone.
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

# Weekly review runbook

How to tell whether the weekly review pipeline is working, what to do when it
isn't, and how to run the checks by hand. Written for 0056, which removed the
template floor and made the key expire weekly.

The one-line version: **late is fine, missing is not.** The background pre-warm
is a latency optimisation; the four-close backfill is the guarantee.

## The cadence is currently a testing one (1 Aug 2026)

`ReviewSchedule.active` is `.twiceDaily` — a review closes **every day at 08:00
and 14:00 local** instead of Sunday at 18:00, so the whole pipeline can be
watched twice a day rather than once a week. Set `ReviewSchedule.active` back to
`.weekly` to ship; that one line is the whole switch.

What the testing cadence does and does not change:

| | Under `.twiceDaily` |
| --- | --- |
| Digest window | still the **trailing seven days**. A six-hour window would sit under the evidence floor and settle silently, which would exercise the give-up path rather than the working one — so consecutive reviews deliberately overlap |
| Close identity | `2026-08-01-08`, not `2026-08-01`. Two closes a day need two identities or the afternoon one is refused as already written. Reverting to `.weekly` restores the plain day key, so no stored review is orphaned |
| Backfill | still four closes — which is **two days**, not a month |
| Notifications | one per close, so up to two a day |
| Desk keys | unchanged. Renewal is driven by key expiry, not by the cadence, so a tighter close schedule does not mint more keys |
| Research corpus | unchanged. Contribution latches per ISO week, so extra closes inside a week contribute nothing extra |

The soak protocol below is written in Sundays. While the testing cadence is on,
read "Sunday" as "close" — its questions about which wake source wins are still
the right ones, but a twice-daily schedule flatters the foreground path, because
people open their phones more often than iOS grants background time.

## Is it working?

Five independent signals. **The delivery ledger is the one that answers the
question you actually care about** — did every active install get its review —
and the rest are cheaper or narrower.

| Signal | Where | Says |
| --- | --- | --- |
| **The delivery sweep** (0063) | the desk's daily summary + its alert | **per install**: settled, or started-and-vanished, or never woke |
| The canary | `Weekly Review Canary` workflow, Mondays 03:00 UTC | the production desk mints, the real model writes, this week |
| The dead man's switch | whatever holds `AM_CANARY_PING_URL` | the canary is still *running* — catches the failures a red build can't |
| Sentry `review.week_abandoned` | error level, tagged `failure_code` | somebody lost a week, and the `detail` says why — but never *who* |
| Sentry `target.open_failed` | warning level, tagged `failure_code` | a tracked app's URL scheme has stopped opening it (0061) |
| Sentry `target.ul_open_failed` | warning level, tagged `failure_code` | a universal-link entry refused to open (0088) — app missing, or the user told iOS to keep that domain in Safari; NOT scheme drift |

### The delivery ledger (0063)

Two pings per install per week, and the pair is the whole diagnosis:

- the **start** ping is `entitlements.issued_at`, which moves on every key
  renewal — the install woke up and asked for the means to write a review;
- the **finish** ping is a row in `review_receipts`, which the device POSTs to
  `/v1/receipt` once a week settles.

```
receipt present             -> settled     (its outcome says produced/silent/failed)
no receipt, renewed lately  -> started_not_finished   <- OURS. This is the alert.
neither                     -> missing_start          <- the device never woke
```

`started_not_finished` is the one worth acting on: the device asked us for a
key and never came back, which is a failure between the key and the disk. Look
at Sentry's `review.week_abandoned` codes for the same window — that is where
the *reason* lives, since the receipt carries a code but Sentry carries the
volume.

`missing_start` is a phone in a drawer, a force-quit app, or an uninstall.
**No server design fixes it** — the review's inputs live on the device — but it
was previously invisible, and an install sitting in this bucket for a month is
worth an email rather than a page.

The daily summary line carries `settled`, `settledFailed`, `startedNotFinished`,
`missingStart` and `deliveryAdvisory`. Watch `settledFailed` beside `settled`:
forty settled weeks that all said `failed` is a healthy-looking number hiding a
total outage.

**`deliveryAdvisory: true` means don't trust it yet.** While every live ledger
row is a `pilot:` id the denominator is pilot installs, which churn with every
reinstall, so silence is ordinary noise rather than a lost customer. One real
subscription row flips it to authoritative — and since payments were removed
from the app (2026-09-16) the app writes only pilot rows, so it stays advisory.
Nothing alerts while it is advisory, and the alert only fires for *newly*
delinquent ids — an uninstalled-but-active install is delinquent forever, and a
daily reminder of a fact nobody can act on is how an alert channel dies.

The grace line is eleven days: a seven-day cadence plus the 48-hour generation
deadline, up to six hours of renewal jitter, and the 26-hour spread between the
first and last timezone to reach a Sunday close. `DELIVERY_WINDOW_DAYS` in
`server/src/desk.ts` is that arithmetic, written down.

Receipts are pruned after 13 weeks. The ledger is operational, not archival.

### The heartbeat query

Still useful on its own — it is the start ping, and it needs no device
cooperation beyond a renewal:

```sql
select count(*) from entitlements
where original_transaction_id like 'pilot:%'
  and issued_at > now() - interval '8 days';
```

is "installs that woke up and tried to write a review this week". Eight days,
not seven, because renewal happens in a three-day window with up to six hours of
per-install jitter.

Split first issues from renewals in the desk's daily summary line
(`pilotFirstIssuesToday` / `pilotRenewalsToday`): renewals are liveness, first
issues are growth.

### Asking about one install

```sql
select week, outcome, error_code, received_on
from review_receipts
where original_transaction_id = $1
order by week desc limit 13;
```

The support answer to "I never got my review": either the weeks are
there and one of them says `failed` with a code, or there are no rows at all and
the device never reported — which, with a recent `issued_at`, means we lost it
and, without one, means their phone never ran the app.

### When `target.open_failed` climbs

A scheme drifted: the app shipped an update and renamed it, and every "Open
<app>" tap for that app now does nothing. Not urgent — the interception still
fires and the reach is still recorded, so only the shortcut out is missing,
which is why it is a warning and not the `.error` that `review.week_abandoned`
is. It is a Monday job, not a page.

The events deliberately do **not** say which app (privacy.md: a report never
names the apps you track — the app is recorded on-device only, for the user's
own Diagnostics screen). So the signal is a *rate*, not a diagnosis. When it
climbs, re-run the scheme testbed from 0061 section H against the top twenty
apps and fix what has moved.

### When `target.ul_open_failed` climbs

Different code, different causes, mostly not ours (0088). A universal-link
open refuses when the app is not installed, or when the user once long-pressed
"Open in Safari" on that domain — iOS remembers that choice per domain,
forever, and `.universalLinksOnly` then reports failure with the app sitting
right there. Neither is drift and the scheme testbed reproduces neither. A
slow burn of these is the expected background rate of user preference; what
would actually mean vendor drift (an app dropping its AASA claim) shows up as
a step change, and the check is the AASA itself:
`curl https://app-site-association.cdn-apple.com/a/v1/<domain>` still naming
the app's bundle id. Keep this rate out of the scheme-drift triage above.

## When something is wrong

### Sentry says `review.week_abandoned`

The `detail` is a `ReviewError.telemetryCode`. It is the whole diagnosis:

| detail | Means | Do |
| --- | --- | --- |
| `upstream_401` / `upstream_403` | the provider refused our key | check the OpenRouter balance and that the key was not deleted; the app invalidates and re-provisions on the next wake by itself |
| `upstream_429` | the provider rate limited us | usually self-clearing; check for a stuck retry loop |
| `upstream_404` | the model id is retired | change `REVIEW_MODEL`, or add one to `REVIEW_MODEL_FALLBACKS` — no app release needed, and rotation delivers it within seven days |
| `missing_key` | no key was obtainable | is `PILOT_MODE` still on? is `PILOT_DAILY_CAP` being hit? |
| `truncated` | the completion hit `max_tokens` mid-JSON | a prompt/budget problem, not a transport one |
| `malformed_response` | unreadable JSON, or an incomplete deck | usually the model; check the canary's deck assertion |
| `save_threw` | generated but not written to disk | the device's storage, not ours |

A burst of these across many installs at the same hour is a provider outage; one
install repeatedly is that device.

### The canary is red

Read its failure line — the assertions are ordered so the first one to fail is
the diagnosis:

1. **expiry ≠ 10 days** — the desk stopped setting `expires_at`. Keys become
   immortal, and the ~90-day cliff returns in a new form.
2. **empty model list** — `REVIEW_MODEL` is unset or the grant shape changed.
3. **lint failed** — the model's copy broke a product rule; check the prompt
   version.
4. **incomplete deck** — the model answered with prose and no card copy. This is
   0053's `deckMode` bug; a week like this is now correctly *failed* rather than
   silently patched from the template.
5. **identical to the baseline** — the model's output is byte-identical to
   `TemplateWriter`'s, which almost always means the model call did not really
   happen.
6. **a fallback wrote it** — the primary is broken and the secondary is quietly
   carrying every review. Fix the primary; do not leave this running.

### The canary is silent

The dead man's switch fires. Most likely: **GitHub disabled the schedule** after
60 days of repository inactivity. Re-enable it and run `workflow_dispatch` once.
This is why the manual trigger exists.

## Running the checks by hand

### The whole loop, locally, in about ten minutes

```bash
scripts/verify-weekly-review.sh
```

Throwaway Postgres, the real desk, a fake OpenRouter that honours `expires_at`,
and the real app in a Simulator. Four passes: a clean install, a renewal at day
eight, a dead key past the deadline (which must produce a **failed** week, not a
template one), and `PILOT_MODE=false`. It also greps the desk log for anything
that should never be in it.

### The canary, on demand

Actions → *Weekly Review Canary* → *Run workflow*. Do this monthly regardless,
to keep the schedule alive.

### Forcing a background wake on a real device

The Simulator cannot schedule `BGTaskScheduler` at all (`submit()` throws
`unavailable` there — the same thing Background App Refresh being off looks
like). On a device, pause in the debugger and:

```
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.impulsemirror.review.weekly.processing"]
```

and, to check that an expired task leaves the week retryable rather than
settled:

```
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateExpirationForTaskWithIdentifier:@"com.impulsemirror.review.weekly.processing"]
```

Watch it with:

```bash
log stream --predicate 'subsystem == "com.impulsemirror" AND category == "review"' --level info
```

### On a user's device

Settings → Diagnostics & Data shows, in order: the plain-English status of the
last closed week, a **Try again** button when it failed, and the last ten
generation attempts with their source, outcome, writer, and error code. That
list is the receipt — it answers "did anything happen last Sunday?" without a
debugger.

## The soak protocol

The one measurement nothing else can make: **how often does the background
pre-warm actually win?** It decides whether a server-sent wake (0056's option
F2, which would cost a device token per install) is ever worth its privacy cost.
Until there is data, the answer is no.

Run it across **two consecutive real Sundays, on at least two devices**, with
different usage shapes — one phone that gets opened on Sunday evening, one that
does not.

For each device and each Sunday, record:

- [ ] Device, iOS version, Low Power Mode on/off, Background App Refresh on/off
- [ ] Whether the app was force-quit going into Sunday
- [ ] From Diagnostics → *Weekly review attempts*: the **source** of the run
      that produced the week (`background` = the pre-warm won, `foreground` =
      the backfill did)
- [ ] The hour of that run, relative to the Sunday 18:00 close
- [ ] Whether a notification arrived, and whether it was noticed
- [ ] Hours between the review being written and first opened

Then answer:

1. In what fraction of device-weeks did `background` win?
2. When it lost, how long did the user wait?
3. Did the provisional notification get noticed, or does it need promoting to
   full authorization after the first open?

**Decision gate.** If `background` wins most Sundays, F2 buys a few hours of
latency for a real privacy cost — don't ship it. If it almost never wins, so
that in practice reviews only appear when someone opens the app, revisit. Either
way the argument is made from this table, not from intuition.

## What was deliberately left manual

- **What an expired OpenRouter key returns on inference.** The docs don't say.
  The app invalidates on 401 *and* 403; if the real answer is 402 or a bare 400,
  the cliff returns in a new form and only a live check will show it. The fake
  provider in the harness returns 401 for expired, revoked, and unknown keys
  alike — that is an assumption, not a measurement.
- **The dashboard checks**: that a minted key is visible with the right limit and
  expiry, and that revoking it produces the failure path we expect.
- **Everything device-only**: the BG handler actually firing, provisional
  notifications arriving without a prompt, tap routing, Low Power Mode.

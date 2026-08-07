---
layout: ../layouts/Legal.astro
title: Privacy Policy
---

# Privacy Policy

_Last updated: August 6, 2026. This is a plain-language summary, not legal advice._

## What you write, and where it goes

Attention Mirror stores everything you log — the apps you reflect on, the reasons
you give in your own words, and your journal entries — **only on
your device**. There is no account. **We never receive what you reflect on**: not
your typed or spoken reasons, not your journal transcripts. Your reflections stay
on your phone, with one exception we spell out below: when the AI writes your
weekly review, that week's reasons go to the AI provider. Nothing else sends them
anywhere.

Because that data lives on your device, **we cannot see it, and we cannot recover
it** if you delete the app.

What the app *does* send is described below. There are two separate things, each
with its own switch in **Settings → Diagnostics & Data**. Neither one ever includes
a word you wrote.

## The two things the app can send

### 1. Crash and error reports — on by default, you can turn it off

When the app crashes, hangs, or fails at something it was supposed to do (like
building your weekly review), we receive a technical report: what broke, where in
the code, the app version, and the device model and OS version. We configure this to
**scrub personal data** — no IP address, no name, no email, and **no session
recording or replay of your screen, ever**.

Failure reports use a **fixed list of internal codes** (for example
`review.digest_empty`), not free text, so a report is structurally incapable of
carrying something you wrote.

These reports are processed by **Sentry**, in the **EU**.

This runs on a **legitimate interest** basis: an app that silently breaks is not a
product we can honestly ship. You can turn it off at any time.

### 2. Anonymous usage counts — on by default, you can turn it off

So we can tell which parts of the app people actually use, we count events like
"finished onboarding", "added a first app", "opened the weekly review". These are
**counts of fixed, named events** — never free text, never the name of an app you
track, never the content of a reflection.

There is **no advertising identifier**, no cross-app or cross-site tracking, and no
personal profile. You can turn it off at any time.

## Research contributions — not in this release

Earlier test builds offered an optional, anonymous weekly tally of which apps you
reached for, so we could write about where people spend their attention. **This
release does not.** There is no research switch in the app, and it sends no
research data of any kind.

If a future update brings it back, it will be **off by default and opt-in only**,
and this page will describe the exact payload, field by field, before the switch
exists.

## This website

- **Cookieless, privacy-first analytics (Plausible).** This counts page views and
  shows aggregate figures like country, referrer, and which pages are popular. It
  **sets no cookies**, stores **nothing on your device**, builds **no personal
  profile**, and does **not** track you across other websites. Your IP address is
  used transiently to derive an approximate country and is **never stored**.
- **Error reporting (Sentry, EU region).** If a page throws a JavaScript error, we
  receive the technical details (what broke, the browser type, the page) so we can
  fix it. We configure it to **scrub personal data**: no IP address, no email, no
  cookies, and **no session recording / replay**.

Both run **only on this website**, both keep data in the **EU**, and neither sells
or shares your data. Because nothing is stored on or read from your device, **there
is no cookie banner** — there is nothing to consent to.

## The server

There is a small server. It does exactly two things:

- **Checks your subscription receipt**, if you subscribe, and hands back a
  usage-capped key so the app can generate AI weekly reviews. It **never sees your
  reviews or your reflections.**
- **Records whether each week's review was written.** When a week finishes, the
  app tells the server one of three words — written, nothing-to-say, or failed —
  along with which week it was and, if it failed, a short code from a fixed list
  (for example `upstream_429`). That is the whole message. It is how we can tell
  that everybody who paid for a weekly review actually got one, and it is the
  only way we can: a review that is never written produces no error to report,
  because nothing ran. It **never includes any part of the review itself** —
  there is no field for that, on purpose — and these records are deleted after
  about three months.

What the subscription check stores is **one opaque number Apple gives us** — the
"original transaction ID" for your subscription — together with when that
subscription runs out and a fingerprint of the AI key we issued. That number is
Apple's, not ours: it is not your name, your email, your Apple Account, or
anything your device already had, and it is the same number whether you reinstall
the app or move to a new phone. We keep it because it is how the server knows
that a request for this week's key is the same subscriber as last week's, and
therefore how it hands out one key per week rather than an unlimited supply.

Apple also tells the server when a subscription **ends, is refunded, or is
revoked**, so the key we issued can be deleted promptly rather than waiting to
expire. Those messages carry the same opaque number and nothing else about you.

While the app is in its **pilot**, there is no subscription to check and weekly
reviews are free. In place of a receipt, the app makes up a random ID for itself
the first time it asks for a key, keeps it in your device's keychain, and sends
it so the server can hand out one key per week. It is not linked to you: not your
name, not your email, not your Apple ID, not any identifier your device already
had. It goes to two requests and nowhere else — asking for a key, and reporting
whether that week's review was written. When the pilot ends, this stops and the
receipt check above takes over.

When your weekly review is written by the AI rather than on your device, the app
sends that week to the AI provider: the counts, and **the reasons you wrote or
spoke that week, in full**. That is the one time your own words leave your
device. It goes with **zero data retention**
required, so the request is only routed to providers that keep nothing
afterwards and do not train on it — but that is a promise about what happens to
it after it arrives, not a claim that it stayed on your phone. If no such provider is
available for the model, the app writes your review on your device instead
rather than sending it somewhere that would keep it.

When the server itself hits an error, the technical details go to **Sentry** (EU),
the same way they do for the app and this website. It is configured to send **no
request or response bodies at all** — so a subscription receipt can never end up
in an error report — and no IP addresses, cookies, or credential headers.

## Diagnostics on your device

The app uses Apple's **MetricKit** — on both iPhone and Mac — to keep a short
on-device record of any crash or hang: a technical summary only, like "crash, app
version 0.1.0". It also keeps a short local list of recent internal failure codes.
Both stay **on your device** and help the app tell you what went wrong, in
**Settings → Diagnostics & Data**.

## Reporting a problem

That screen has a **Report a problem** button. Tapping it opens a **prefilled
GitHub issue in your browser** — the app sends nothing. You read the whole thing
and press submit yourself, on your own GitHub account, and you can edit or delete
any of it first.

When diagnostics are on, the prefilled part contains your app version, your
operating system's major version (not the exact release), the MetricKit crash
summary, and recent failure codes. When they're off, it contains none of that and
says so. It never contains the apps you track, your reasons, or anything you wrote
or spoke.

**Anything you type into that form is visible to us, and would become public if the
repository is ever opened up.** The form says so above the box — please don't paste
anything there you'd rather keep private. There is also a **Share diagnostics file**
option on the same screen if you'd rather send the same information through a
channel of your own choosing.

## Permissions

Attention Mirror uses Apple's Shortcuts and App Intents to show a reflection when
you open an app, and can deep-link you back to that app. It does not read your
messages, contacts, location, or browsing history.

## What we never do

No advertising. No advertising identifier. No selling or sharing of your data. No
cross-app or cross-site tracking. No personal profile. No session recording of your
screen. No cookies on this website. **And we never receive the words you write or
speak in the app** — not on our server, not in any log. The one place they go is
the AI provider, when the AI writes your weekly review, as described above.

## Changes

If a future version ever collects or transmits more than what's described here, this
page will be updated **before** that happens, and any new collection in the app will
be clearly disclosed — and, where it touches anything sensitive, **opt-in**.

## Contact

Questions? Open an issue at
[github.com/crs48/attention-mirror](https://github.com/crs48/attention-mirror).

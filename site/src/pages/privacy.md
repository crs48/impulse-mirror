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
your typed or spoken reasons, not your journal transcripts, not the websites you
track. Your reflections stay on your phone unless **you** export them, with one
exception we spell out below: when the AI writes your weekly review, that week's
reasons go to the AI provider. Nothing else sends them anywhere.

Because that data lives on your device, **we cannot see it, and we cannot recover
it** if you delete the app.

What the app *does* send is described below. Three of the four are background
streams, each with its own switch in **Settings → Diagnostics & Data**, and none of
those three ever includes a word you wrote. The fourth is different in kind: it only
happens when you tap **Request an app** and type the name of an app you'd like us to
support, so it has no switch — it simply never happens unless you do it.

## The four things the app can send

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

### 3. The anonymous research tally — OFF unless you explicitly turn it on

We publish writing about where people spend their attention. If — and only if — you
explicitly opt in, the app sends **one anonymous tally per week**, containing for
each combination:

- **which app**, from a fixed list we ship (anything not on that list is reported
  only as "other" — your own app names are never sent). That list grew from 33
  apps to about 145 in the August 2026 update, so an app that used to be
  reported only as "other" may now be reported as itself;
- **which category** it belongs to (social, games, shopping and so on). For
  **dating and news apps, the category is all that is sent** — the app itself
  is not. A reach for a dating app is reported as "dating", and a reach for a
  news app as "news", so which dating app or which news outlet never leaves
  your device at all;
- **which hour** of the day (0–23), not a timestamp;
- **how many** reaches.

Alongside those, each tally carries the ISO week it covers, the app's marketing
version, and whether it came from iOS or macOS — so we can tell the two
platforms apart and notice a bad release. No build number, no device model, no
OS point release: that combination would be a fingerprint.

That is every field. Earlier versions carried empty placeholder slots for a
reason category and a decision-speed bucket; neither was ever measured, and as
of the July 2026 update the slots themselves are gone. Your reflections are your own free-typed
or spoken words. They are never part of this tally, and we will not convert them
into categories behind your back. (They are not device-only in every
case — see "The server" below.) If a future version
measures anything new, this page and the in-app disclosure will say so before
it happens.

That is the entire payload. It contains **no identifier of any kind** — no account,
no device ID, no advertising ID, no random install ID, nothing that links this week's
tally to last week's or to your subscription. Every website you track is
excluded entirely.

Because even an hour-by-hour pattern of app use can touch on how you were
feeling, we treat this as **health-adjacent information**. That is why it requires your **explicit, separate
opt-in**, is never bundled into another switch, is off until you turn it on, and can
be turned off at any moment.

**What withdrawal means, precisely.** Turning it off stops all future contributions
immediately, and you will not appear in any analysis we run afterward. But because we
deliberately keep **no identifier**, we have no way to find your past tallies and
delete them — there is nothing linking them to you, which is exactly what makes them
anonymous. We would rather be honest about that trade than hold an ID we would then
have to promise to protect.

**How we publish.** Nothing is published unless at least **50 separate weekly
contributions** fall into the same group. When too few people have contributed to
answer a question, we say so instead of publishing a thin number.

### 4. An app you asked us to support — only when you ask, each time

If an app you want isn't in the app's catalog, there's a **Request an app**
button at the bottom of the list. If you use it, we receive exactly three
things: **the app name you typed**, whether you're on iOS or macOS, and the app
version. Nothing else, and nothing at all unless you tap Send.

This is the **one place** words you type reach our server, which is why it is
kept as narrow as it is:

- **One field, and it's for an app name.** There's no email field and no "tell
  us more" box, deliberately. We don't ask who you are, so we can't write back,
  and there's nothing to write back to.
- **No identifier of any kind.** No device id, no account, no IP kept. Your
  request can't be linked to you, to your reflections, or to anything else you
  send us. As with the research tally, that also means we can't find a past
  request to delete it, because nothing connects it to you.
- **The name is limited to 64 characters and to the characters app names
  actually contain** — letters, digits, spaces and a little punctuation. That
  limit is enforced both in the app and in our database.
- **It's never written to a log.** It goes into a list of requested apps and to
  a notification that tells us somebody asked. That's all.
- **It isn't tied to any of the switches above.** It isn't a background stream
  we could leave running; nothing is sent unless you type a name and tap Send,
  every time.

When an app you requested becomes available, the app tells you **on your own
home screen** — it compares what you asked for against the apps it now supports.
That happens entirely on your device and involves no message from us.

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

There is a small server. It does exactly four things:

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
- **Receives the anonymous weekly tally** described above, if you turned it on. It is
  stored so that it **cannot be joined to your subscription**: separate tables, a
  separate database account, and no shared identifier to join on.
- **Receives app requests**, if you send one. The app name goes into a list of
  requested apps and into a notification that tells us somebody asked. Like the
  tally, that list has **no column that could join it to your subscription** —
  the question it can answer is "how many people asked for this app", never
  "who asked".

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
whether that week's review was written — and in particular it is **never** sent
with the anonymous research tally, so the "cannot be joined to your subscription"
promise above holds for it too. When the pilot ends, this stops and the receipt
check above takes over.

When your weekly review is written by the AI rather than on your device, the app
sends that week to the AI provider: the counts, and **the reasons you wrote or
spoke that week, in full**. That is the one time your own words leave your
device without you exporting them. It goes with **zero data retention**
required, so the request is only routed to providers that keep nothing
afterwards and do not train on it — but that is a promise about what happens to
it after it arrives, not a claim that it stayed on your phone. If no such provider is
available for the model, the app writes your review on your device instead
rather than sending it somewhere that would keep it.

When the server itself hits an error, the technical details go to **Sentry** (EU),
the same way they do for the app and this website. It is configured to send **no
request or response bodies at all** — so a subscription receipt or a weekly tally
can never end up in an error report — and no IP addresses, cookies, or credential
headers.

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
screen. No cookies on this website. **And we never receive the reflections and
journal entries you write or speak in the app** — not on our server, not in any
log. The one place they go is the AI provider, when the AI writes your weekly
review, as described above. The single exception, and it is one you type on
purpose each time, is the app name in a request under section 4.

## Changes

If a future version ever collects or transmits more than what's described here, this
page will be updated **before** that happens, and any new collection in the app will
be clearly disclosed — and, where it touches anything sensitive, **opt-in**.

## Contact

Questions? Open an issue at
[github.com/crs48/attention-mirror](https://github.com/crs48/attention-mirror).

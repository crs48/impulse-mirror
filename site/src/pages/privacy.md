---
layout: ../layouts/Legal.astro
title: Privacy Policy
---

# Privacy Policy

<p style="font-size:14px;color:var(--text-faint)">Last updated: August 22, 2026. A plain-language summary, not legal advice.</p>

<div style="background:var(--color-chip);border-radius:18px;padding:20px 24px;margin:28px 0 0">
  <p style="font-size:16px;line-height:1.6;font-weight:590;margin:0;color:var(--text);text-wrap:pretty">The short version: everything you reflect on and write stays on your phone, and we never receive it. The one exception: when the AI writes your weekly review, that week's reasons go to the AI provider — which is required to keep nothing and train on nothing.</p>
</div>

## What stays on your device

The apps you reflect on, the reasons you give in your own words, and your
journal entries live only on your device. There is no account. Because we never
hold your data, we cannot see it — and we cannot recover it if you delete the
app. A device backup is the only copy.

## The two things the app can send

Both are on by default, each has its own switch in **Settings → Diagnostics &
Data**, and neither can ever include a word you wrote:

**Crash and error reports.** When the app breaks, we receive a technical
report — what failed, where in the code, the app version, device model and OS.
Personal data is scrubbed: no IP address, no name, no email, and never any
recording of your screen. Failures use a fixed list of internal codes, not free
text, so a report is structurally incapable of carrying your words. Processed
by Sentry, in the EU.

**Anonymous usage counts.** Counts of fixed, named events like "finished
onboarding" or "opened the weekly review" — never free text, never the name of
an app you track. No advertising identifier, no cross-app tracking, no personal
profile.

## The weekly AI review

When the AI writes your weekly review, the app sends that week's counts and
reasons — in full — to the AI provider. This is the one time your own words
leave your device. The request goes only to providers that keep nothing
afterwards and don't train on it; if no such provider is available, the app
writes the review on your device instead.

## The server

A small server does exactly two things. It checks your subscription receipt, if
you subscribe, and hands back a usage-capped key so the app can generate weekly
reviews — it never sees your reviews or reflections. What it stores is one
opaque number Apple issues for your subscription (not your name, email, or
Apple Account), so it can hand out one key per week rather than an unlimited
supply.

It also records whether each week's review was written — one of three words:
written, nothing-to-say, or failed — so we can tell that everybody who paid
actually got their review. That record never includes any part of the review
itself (there's no field for it, on purpose) and is deleted after about three
months.

## Reporting a problem

The **Report a problem** button opens a prefilled email in your own mail app —
the app sends nothing itself. You can read, edit, or delete every part before
sending. The prefilled part contains only technical details (app version, OS
major version, crash summaries), never the apps you track or anything you wrote
or spoke. Sending it shows us your email address; reports go to our support
inbox and are never public.

## This website

The site uses cookieless analytics (Plausible) that counts page views without
storing anything on your device or tracking you across sites, and error
reporting (Sentry) with personal data scrubbed. Both keep data in the EU.
Nothing is stored on or read from your device — which is why there's no cookie
banner.

## What we never do

No advertising. No advertising identifier. No selling or sharing of your data.
No cross-app or cross-site tracking. No personal profile. No session recording.
And we never receive the words you write or speak in the app — not on our
server, not in any log. The one place they go is the AI provider, for your
weekly review, as described above.

## Deleting your data

Delete the app and your reflections go with it. There is no copy anywhere else,
so there is nothing to request and no one to ask.

## Changes

If a future version ever collects or transmits more than what's described here,
this page will be updated before that happens — and anything touching sensitive
data will be opt-in.

<p style="font-size:14px;line-height:1.6;color:var(--text-faint);margin:40px 0 0;padding-top:24px;border-top:0.5px solid rgba(60,60,67,0.15);text-wrap:pretty">Questions? Email <a href="mailto:hello@impulsemirror.com" style="color:var(--text-mute)">hello@impulsemirror.com</a> or visit <a href="/support" style="color:var(--text-mute)">Help &amp; Support</a>.</p>

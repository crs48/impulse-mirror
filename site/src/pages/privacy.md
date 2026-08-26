---
layout: ../layouts/Legal.astro
title: Privacy Policy
---

# Privacy Policy

<p style="font-size:14px;color:var(--text-faint)">Last updated: August 26, 2026. A plain-language summary, not legal advice.</p>

<div style="background:var(--color-chip);border-radius:18px;padding:20px 24px;margin:28px 0 0">
  <p style="font-size:16px;line-height:1.6;font-weight:590;margin:0;color:var(--text);text-wrap:pretty">The short version: the app records nothing at all unless a week study you bought is running, and everything a study records stays on your phone. Your words leave your device exactly once: the one report step of the study you paid for, and neither our server nor the AI provider keeps them.</p>
</div>

## Nothing is recorded outside a study

This is the simplest fact about the app, so it comes first. There is no
background tracking, no always-on logging, and no tally quietly building up.
You are either in the middle of a one-week study you bought, or the app is
recording nothing: opening your apps records nothing, and even the "when this
app opens" automation you set up for a past study passes straight through
without logging anything once its study ends.

## What stays on your device

Everything a study records lives only on your device: the app you chose to
mirror, every reach it counted, the reasons you gave in your own words, your
journal, your baseline and closing survey answers, and every finished report.
There is no account. Because we never hold your data, we cannot see it, and
we cannot recover it if you delete the app. A device backup is the only copy.

**Answers you typed before deciding not to buy.** The three baseline
questions come before the purchase step, so if you answer them and stop
there, those answers stay on your device so you can pick up where you left
off. They are never sent anywhere. If you'd rather they were gone, Settings →
Studies → **Delete saved answers** removes them.

## The one time your words leave your device

At the end of your study week, the app makes one request to our server: it
sends that week's written reasons so an AI model can sort them into threads
and pick out quotes for your report. That is the report step you bought, and
it is the only time anything you wrote leaves your device.

What happens to that request: our server passes your reasons to the AI model
provider (we use OpenRouter, routed only to endpoints that keep nothing and
train on nothing), gets back labels and selections rather than new text, and
returns them to your phone, which builds the report itself. Our server stores
none of it; there is no log with your words in it, on purpose. Your survey
answers are never part of this request; the report reads your week against
them entirely on your device.

If this step fails, the app retries until it works. If it can't work, your
report is built on your device without the AI-sorted sections.

## The two things the app can send

Both are on by default, each has its own switch in **Settings → Diagnostics &
Data**, and neither can ever include a word you wrote:

**Crash and error reports.** When the app breaks, we receive a technical
report describing what failed, where in the code, the app version, device
model and OS. Personal data is scrubbed: no IP address, no name, no email,
and never any recording of your screen. Failures use a fixed list of internal
codes, not free text, so a report is structurally incapable of carrying your
words. Processed by Sentry, in the EU.

**Anonymous usage counts.** Counts of fixed, named events like "finished
onboarding," never free text, and never the name of an app you study. No
advertising identifier, no cross-app tracking, no personal profile.

## The server

A small server does two jobs, and neither involves reading your data.

First, when you buy a study, it checks the purchase with Apple and issues the
credit your report step later presents. What it stores is the opaque
transaction number Apple mints for the purchase, which tier you paid, and the
credit itself: not your name, email, or Apple Account. Keeping that record is
also your safety net, because it lets a reinstalled device restore a study it
already paid for.

Second, it answers the one report request described above, keeping nothing.

The app also tells the server whether your report was actually built, using a
short receipt: a date, one word for the outcome, and a random ID the app made
up for itself and keeps in your keychain. That ID is not your name, email,
Apple ID, or any identifier your device already had; the receipt has no field
that could carry your content, and it is deleted after about three months.
The receipt exists so we can tell that everyone who paid actually got their
report.

## Reporting a problem

The **Report a problem** button opens a prefilled email in your own mail app;
the app sends nothing itself. You can read, edit, or delete every part before
sending. The prefilled part contains only technical details (app version, OS
major version, crash summaries), never the app you studied or anything you
wrote or spoke. Sending it shows us your email address; reports go to our
support inbox and are never public.

## This website

The site uses cookieless analytics (Plausible) that counts page views without
storing anything on your device or tracking you across sites, and error
reporting (Sentry) with personal data scrubbed. Both keep data in the EU.
Nothing is stored on or read from your device, which is why there's no cookie
banner.

## What we never do

No advertising. No advertising identifier. No selling or sharing of your
data. No cross-app or cross-site tracking. No personal profile. No session
recording. No logging outside a study you bought. And we never keep the words
you write or speak in the app: not on our server, not in any log. The one
place they go is the report step described above, once, for the study you
paid for.

## Deleting your data

Delete the app and your studies, reflections, and reports go with it. There
is no copy anywhere else, so there is nothing to request and no one to ask.
(The purchase record our server keeps has nothing of yours in it beyond
Apple's transaction number; email us if you want even that removed.)

## Changes

If a future version ever collects or transmits more than what's described
here, this page will be updated before that happens, and anything touching
sensitive data will be opt-in.

<p style="font-size:14px;line-height:1.6;color:var(--text-faint);margin:40px 0 0;padding-top:24px;border-top:0.5px solid rgba(60,60,67,0.15);text-wrap:pretty">Questions? Email <a href="mailto:hello@impulsemirror.com" style="color:var(--text-mute)">hello@impulsemirror.com</a> or visit <a href="/support" style="color:var(--text-mute)">Help &amp; Support</a>.</p>

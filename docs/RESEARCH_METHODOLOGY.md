# Research Methodology and Selection Bias

> **Not running as of the launch build (0066).** The corpus is parked: the
> opt-in lives behind `#if DEBUG`, consent defaults off, and no shipping build
> can contribute. No data is being collected, so nothing described here is
> being published. This page is kept as the design record and as the standard
> any revival has to meet — if the corpus comes back, this is the document that
> has to be true again first, alongside `privacy.md` and the in-app disclosure.

_Standing statement for anything we publish from the Impulse Mirror corpus
(0052, serving [0008](explorations/0008_[_]_RESEARCH_BLOG_AND_DATA_JOURNALISM.md))._

_Last updated: August 6, 2026._

Every post drawing on the corpus links here. If a claim in a post cannot be
traced to something on this page, treat the claim as unsupported.

## Where the data comes from

Impulse Mirror asks people, at the moment they reach for an app, why they are
reaching for it — in their own words. Those words are never part of the research
tally, and we never receive them. If — and
only if — a user explicitly turns on **Contribute to research** in Settings →
Diagnostics & Data, their device sends **one anonymous tally per week**.

The tally is a set of counted buckets. Each bucket is:

| Field | Domain | Notes |
|---|---|---|
| app | 194 shipped codes + `other` (0094; 192 at 0088, 145 at 0061, 33 before that) | Anything off the list is `other`. Never a name. **Absent entirely for dating and news** — see below. |
| category | 16 codes + `other` | The app's category. Sent on every cell. |
| hour | 0–23 | Local hour. Not a timestamp. |
| reaches | count | How many reaches in that app × hour bucket. |

> **Model note (July 2026, 0045/0054).** The app moved to a free-text-first
> reflection: users write or speak why they reached, and no reason bucket is
> collected. For a year the wire format carried placeholder slots for a reason
> code (always `none`) and a decision-speed bucket (always `quick`); neither
> was a measurement, and the 0054 cleanup removed the slots from the wire
> format and the database rather than leaving constants that an analysis could
> mistake for data. The corpus is app × hour × reach counts, full stop. Any
> post claiming a reason, deliberation, or opened/walked-away finding from
> post-July-2026 contributions is wrong. Whether a reason dimension ever
> returns (a validated tagger plus explicit user confirmation) is an open
> product/research decision that would come with a new schema version and an
> update here first.

Plus, per weekly tally: the ISO week, the app's marketing version, and the
platform (iOS or macOS).

**That is the whole dataset.** There is no identifier of any kind — no account,
no device ID, no advertising ID, no install ID, nothing linking one week's tally
to another's or to a subscription. Every tracked website is excluded entirely.
(There is no per-app "sensitive" flag any more — 0054 went flat: one app-level
Face ID lock. Off-registry apps collapse to `other` and dating-app codes are
withheld at publish, so no exclusion dimension was lost that names could leak
through.)

**Dating and news bucket on the device (0061).** For those two categories the
payload carries the category and no app: which dating app, or which news
outlet, is never sent. The reasoning is worth stating because an earlier draft
of 0061 got it wrong. A *published* finding here is aggregate statistics over
at least 50 contributions from rows with no identifier of any kind — that is
not personal data, so Art. 9 does not reach it, and "dating apps peak at 11pm"
is publishable. The exposure was always the single weekly payload, the one
place the data is about one person. Bucketing closes that directly, which is a
better guarantee than sending the app and promising not to publish it. It also
retires the hand-maintained withheld-code list, which had to be edited every
time the catalog grew and had already gone stale once.

One consequence of a per-app code vocabulary, stated plainly (0061): the
published slice is the **popular head** of the catalog, not everything people
track. A finding is only published once enough separate contributors share it,
and as the catalog grows the long tail of apps never clears that bar. So
"people reach for X at this hour" describes the apps enough people have in
common — it is not a census of what is tracked.

## What this dataset cannot do, structurally

These are not caveats we might work around later. They are consequences of the
design, and any post that appears to overcome one of them is wrong.

- **No retention, no cohorts, no per-person anything.** With no identifier we
  cannot say whether people come back, whether behaviour changes over time for a
  given person, or how many distinct people contributed. We can count
  *contributions*, not *contributors*.
- **No within-week sequence.** A tally is counts, not a log. "Bounced off
  Instagram, then opened TikTok 30 seconds later" is not recoverable.
- **No causality, no feelings.** We observe that someone reached for an app at
  some hour. We cannot show why, what they felt, or what it caused. There is no
  reason dimension in the corpus (see the model note), and one must never be
  silently backfilled from derived tags.
- **`other` is a blind spot with a bias.** An app not on our shipped list is
  invisible until we add it in a release. Rising apps are systematically
  under-counted, and adding an app changes the series.

**One thing that did not change when the pilot started (0053).** The app now
mints a per-install uuid to ask the entitlement desk for a free weekly review
key, and that uuid is a ledger primary key on the server. It is **not** in the
corpus and cannot be: the payload has a closed key set, the app sends the id to
one route and no other, and `TelemetryTests.testPilotIdNeverReachesAContribution`
fails the build if that stops being true. The "no identifier, therefore no
contributors count" limitation above is unchanged — and it is worth naming that
the temptation runs the other way, since a per-install id would make retention
answerable. It stays out.

## Who is in it — the selection bias, named

The population is not "phone users". It is not even "Impulse Mirror users". It
is:

> people who **heard about** an attention-reflection app, **installed** it,
> **completed** a Shortcuts automation setup, **kept using it** for at least a
> week, **found** the research toggle, and **chose** to turn it on.

Every one of those steps selects. Directionally, we should expect the corpus to
over-represent people who are already worried about their phone use, who are
comfortable with Shortcuts, who are inclined to share data for research, and who
are in the app's marketing reach (English-language, iOS-first, developer- and
tech-adjacent early on).

**We do not correct for this and we cannot.** Two things we do instead:

1. **Say the population out loud in every post**, in the post, not only here.
2. **Calibrate against a representative panel** (per 0008: Prolific or Positly)
   before making any claim of the form "people do X". Until a panel run exists,
   posts say "contributors" — never "people", "users", or "Gen Z".

## The publication gate

Nothing is published except through the `publishable_app_by_hour` view
([`server/drizzle/0002_drop_unmeasured_dimensions.sql`](../server/drizzle/0002_drop_unmeasured_dimensions.sql)).
A group is publishable only when **both** hold:

- at least **50 distinct contributions**, and
- those contributions span at least **4 distinct ISO weeks**.

`k = 50` matches Google's Privacy Sandbox threshold. The four-week floor exists
because we have no device identifier: without it, a single enthusiastic device
contributing every week could satisfy a raw count of 50 on its own. With it, one
device would need to run for a year — and even then the guarantee we publish is
worded to match exactly what the SQL computes:

> at least 50 separate weekly contributions, spread over at least 4 weeks

not "50 people". We do not know how many people. Claiming otherwise would be the
easiest and worst mistake available to us.

**The cost of the gate is real and is the point.** Relative to a threshold of 3,
roughly 65% of cohorts survive `k=5` and 38% survive `k=10`; at `k=50` only broad
groupings survive. Early posts will be able to say "across contributors, reaches for
Instagram peak late in the evening" and will *not* be able to say "for
Pinterest users in Ireland on Tuesdays". When a question does not clear the gate, **the post says
so** rather than reporting a thin number.

### Withheld categories

Dating-app codes (`tinder`, `hinge`, `bumble`) are **stored but never published**.
A statement of the form "people reach for a dating app at 11pm" borders an
inference about sex life — a GDPR Article 9 special category this methodology
has not worked through. The SQL publishable view enforces the exclusion
(server-side only, deliberately — 0054). Revisit only with a deliberate
decision and an update here.

## Legal and ethical basis

Even without a reason dimension, publishing an inference that links an app to
an hour-of-day pattern can edge toward an emotional-state inference, so the
corpus is still treated as processing **health-adjacent, potentially Article 9
special-category data**, on the ICO's intent-based test. Consequences, all
enforced in code:

- Consent is **explicit, separate, and never bundled** with the crash or usage
  toggles ([`TelemetryScope`](../ImpulseMirror/Core/TelemetryConsent.swift)).
- It is **off until turned on**. No pre-ticked box.
- The user sees the **field-by-field disclosure** before opting in
  ([`ResearchDisclosureView`](../ImpulseMirror/Help/DiagnosticsView.swift)).
- Withdrawal is immediate, and we state plainly that it **cannot mean erasure**,
  because holding an identifier to enable erasure would defeat the anonymity.

> **Open item, tracked honestly:** this analysis has not yet been reviewed by a
> lawyer. Until it has, the corpus should collect but **nothing should be
> published**. The gate above is necessary, not sufficient.

## Reproducibility

For each post:

- the **k-anonymised aggregate table** is committed under
  `docs/research/<slug>/` alongside the post, so a reader can recompute every
  chart from the same numbers we used;
- the **query** is the named `publishable_*` view, quoted in the post;
- the **contribution and week counts** are printed next to every figure;
- corrections are appended to the post, not silently edited in.

We publish the aggregates rather than the corpus. The corpus itself is never
released: even without identifiers, releasing raw weekly tallies invites
linkage attacks we have not modelled.

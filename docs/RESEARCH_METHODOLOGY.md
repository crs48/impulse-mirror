# Research Methodology and Selection Bias

_Standing statement for anything we publish from the Attention Mirror corpus
(0052, serving [0008](explorations/0008_[_]_RESEARCH_BLOG_AND_DATA_JOURNALISM.md))._

_Last updated: July 25, 2026._

Every post drawing on the corpus links here. If a claim in a post cannot be
traced to something on this page, treat the claim as unsupported.

## Where the data comes from

Attention Mirror asks people, at the moment they reach for an app, why they are
reaching for it. If — and only if — a user explicitly turns on **Contribute to
research** in Settings → Diagnostics & Data, their device sends **one anonymous
tally per week**.

The tally is a set of counted buckets. Each bucket is:

| Field | Domain | Notes |
|---|---|---|
| app | 33 shipped codes + `other` | Anything off the list is `other`. Never a name. |
| reason | 13 fixed codes + `none` | **Currently always `none`** — see the model note below. Never the user's own words. |
| hour | 0–23 | Local hour. Not a timestamp. |
| reaches / opens | counts | Reaches, and how many ended in opening the app. |
| deliberation | `quick` / `considered` / `long` | **Currently a constant placeholder (`quick`) carrying no signal** — see the model note below. Never a duration. |

> **Model note (July 2026, 0045).** The app moved to a free-text-first
> reflection: users write or speak why they reached, and no reason bucket is
> collected from them any more. The on-device tagger that could derive a bucket
> from the words is unvalidated, and derived buckets must not be published as if
> self-reported — so every cell currently reports `reason: none`. Decision
> timing is likewise no longer recorded; to keep the deployed server's strict
> schema satisfied without a server change, every cell fills the deliberation
> slot with the **constant `quick`**. That value is a placeholder, not a
> measurement: it is identical on every row, carries zero information, and
> **must be excluded from any analysis**. A `deliberation` distribution from
> post-July-2026 contributions that is 100% `quick` is this placeholder, not a
> finding. Both dimensions are dormant, not deleted: whether they return (a
> validated tagger, an explicit "sounds right?" confirmation step, a re-added
> timer) is an open product/research decision. Until it is made, the corpus is
> app × hour × reach/open counts, and any post claiming a reason or
> deliberation finding from post-July-2026 contributions is wrong.

Plus, per weekly tally: the ISO week, the app's marketing version, and the
platform (iOS or macOS).

**That is the whole dataset.** There is no identifier of any kind — no account,
no device ID, no advertising ID, no install ID, nothing linking one week's tally
to another's or to a subscription. Anything a user marked *sensitive* is excluded,
and so is every tracked website.

## What this dataset cannot do, structurally

These are not caveats we might work around later. They are consequences of the
design, and any post that appears to overcome one of them is wrong.

- **No retention, no cohorts, no per-person anything.** With no identifier we
  cannot say whether people come back, whether behaviour changes over time for a
  given person, or how many distinct people contributed. We can count
  *contributions*, not *contributors*.
- **No within-week sequence.** A tally is counts, not a log. "Bounced off
  Instagram, then opened TikTok 30 seconds later" is not recoverable.
- **No causality.** We observe a reason someone selected next to an app they
  reached for. We cannot show that the feeling caused the reach, that the reach
  caused the feeling, or that either caused anything downstream.
- **The reason field, when populated, is self-reported from a fixed list.** It
  is what someone was willing to tap at the instant they wanted to open an app —
  interesting, and not the same as what they felt. (Per the model note above it
  is currently always `none`; it must never be silently backfilled from derived
  tags.)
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

The population is not "phone users". It is not even "Attention Mirror users". It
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

Nothing is published except through the `publishable_*` views in
[`server/drizzle/0001_corpus.sql`](../server/drizzle/0001_corpus.sql). A group is
publishable only when **both** hold:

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
groupings survive. Early posts will be able to say "across contributors, `lonely`
peaks late in the evening" and will *not* be able to say "for Pinterest users in
Ireland on Tuesdays". When a question does not clear the gate, **the post says
so** rather than reporting a thin number.

### Withheld categories

Dating-app codes (`tinder`, `hinge`, `bumble`) are **stored but never published**.
A statement of the form "people reach for a dating app when lonely at 11pm" is an
inference about sex life — a GDPR Article 9 special category distinct from the
mood question the corpus was designed around, and one this methodology has not
worked through. Both the SQL views and
[`AppCode.withheldFromPublication`](../AttentionMirror/Core/ResearchPayload.swift)
enforce the exclusion. Revisit only with a deliberate decision and an update here.

## Legal and ethical basis

The reason taxonomy includes `lonely` and `anxious`, and the app already writes
mood to Apple Health as `HKStateOfMind`. Publishing an inference linking an app to
an emotional state is therefore treated as processing **health-adjacent, likely
Article 9 special-category data**, on the ICO's intent-based test. Consequences,
all enforced in code:

- Consent is **explicit, separate, and never bundled** with the crash or usage
  toggles ([`TelemetryScope`](../AttentionMirror/Core/TelemetryConsent.swift)).
- It is **off until turned on**. No pre-ticked box.
- The user sees the **field-by-field disclosure** before opting in
  ([`ResearchDisclosureView`](../AttentionMirror/Help/DiagnosticsView.swift)).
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

# Attention Mirror — The Science of Reflection and Habit Change

> **Status:** Exploration (science grounding, not a feature spec). This doc
> assembles the empirical and theoretical case for Attention Mirror's central
> bet: that **a short moment of awareness — "why are you reaching for this?" —
> interposed between cue and action can shift a habit**, *without* blocking,
> shaming, or locking anyone out. It maps each mechanism in the literature onto
> the code that already exists in the repo, and turns the findings into concrete
> product recommendations.
>
> Builds on and cross-references:
> [0001 — Interception & Data Architecture](0001_%5Bx%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)
> (the PNAS *one sec* "dismiss is strongest" finding),
> [0004 — Mid-Session Check-Ins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
> (EMA/ESM reactivity), and
> [0012 — Reflective Journaling](0012_%5B_%5D_REFLECTIVE_JOURNALING_AUDIO_VIDEO.md).

## Problem Statement

Attention Mirror is built on a single, falsifiable hypothesis:

> Inserting **one introspective question** — *"Why are you opening this?"* —
> between the impulse and the app, and then **mirroring the pattern back** over
> time, is enough to change how often and how mindlessly people reach for
> social media, porn, dating apps, chat apps, and games.

The app is **deliberately non-blocking** ([`README.md`](../../README.md)): no
countdown lockouts, no streaks, no guilt. The *only* intervention is the
question, plus an optional voluntary pause and an honest mirror of one's own
behavior. That is a strong, narrow claim. This exploration asks:

1. **Is there real science** that *awareness of the urge* — bringing attention
   to *why* you reach — changes the behavior? Or is this wishful design?
2. **Through what mechanisms** does reflection work (when it works), and how
   strong is each effect?
3. **Where does it fail or backfire**, so we don't oversell it?
4. **What do those mechanisms tell us to build** — concretely, in this codebase?

The honest framing: there is **no single study** proving "ask why before
Instagram → less Instagram." But there are **six convergent research traditions**
— addiction medicine, mindfulness science, behavioral self-monitoring, social
psychology of planning, motivational counseling, and HCI digital-wellbeing
trials — that each support a *piece* of the thesis. Attention Mirror is, in
effect, a stack of independently-validated mechanisms. This doc lays out that
stack and grades the evidence.

## Executive Summary

- **The core move has a name in addiction medicine: awareness *of* the urge,
  not suppression *of* it.** Judson Brewer's mindfulness work treats craving as
  something to *recognize and investigate* ("RAIN") rather than fight. His
  smoking RCT found **~31% abstinence vs ~6%** for the gold-standard program, and
  a later app study showed the effect was **mechanistically specific to the
  awareness training** (reduced brain reactivity to cues tracked reduced
  smoking) ([PMC: Craving to Quit RCT](https://pmc.ncbi.nlm.nih.gov/articles/PMC7297096/),
  [Brewer 2011, PubMed](https://pubmed.ncbi.nlm.nih.gov/21723049/)).
- **Marlatt's "urge surfing"** reframes a craving as a wave that *peaks and
  passes* (typically within ~20–30 min) if observed rather than acted on. This
  is *exactly* what the app's **"sit with it" timer** operationalizes
  ([PositivePsychology: Urge Surfing](https://positivepsychology.com/urge-surfing/),
  [PMC: MBRP mechanisms](https://pmc.ncbi.nlm.nih.gov/articles/PMC5441879/)).
- **Self-monitoring is *reactive*: "that which is measured improves."** Merely
  recording a behavior changes its frequency — the central finding of decades of
  self-monitoring research, and the literal definition of *reactivity*. Attention
  Mirror's `Attempt` log *is* a self-monitoring instrument
  ([OpenAccessPub review](https://openaccesspub.org/behavior-therapy-and-mental-health/article/386)).
- **The strongest real-world evidence for this exact UX is the PNAS *one sec*
  trial:** a deliberation message + brief friction + an easy *dismiss* option.
  **36% of intercepted attempts were abandoned**, and attempts dropped **~37%
  over six weeks** ([PNAS 2023](https://www.pnas.org/doi/10.1073/pnas.2213114120)).
  0001 already leaned on this; the new nuance is that the *deliberation prompt*
  is doing causal work, not just the delay.
- **Two effects worth adding to the product, not just citing:**
  **implementation intentions** ("if I open X out of boredom, then I'll…") have a
  **medium-to-large effect (d ≈ 0.65)** across 94 studies; and the
  **question-behavior effect** (asking about intention nudges the behavior) is
  **real but small** (SMD ≈ 0.09–0.14). The first is a feature we don't have yet;
  the second we get for free just by asking the question.
- **Recommendation:** keep the non-blocking ethos, but explicitly *engineer the
  six mechanisms in* — frame the question as *awareness, not interrogation*; make
  the **mirror** a self-monitoring feedback loop (reactivity); turn **"sit with
  it"** into true urge-surfing with normalized "this will pass" language; add an
  optional **if-then plan** ("WOOP") path for motivated users; and use
  **autonomy-supportive, non-judgmental** copy throughout (Self-Determination
  Theory + Motivational Interviewing). Grade and *measure* each effect via the
  existing `Attempt` / mirror data, since the app is its own n-of-1 trial.

## Current State In The Repository

The app already implements most of the *substrate* the science needs. The
following is the real reflection machinery (paths verified against the codebase):

| Mechanism (science) | Where it lives today | What it does |
|---|---|---|
| The interruptive question | [`Reflection/ReflectionView.swift`](../../AttentionMirror/Reflection/ReflectionView.swift) | Presents "Why are you reaching for *app*?" with a voice mic + 6 capped reasons |
| Reason taxonomy | [`Core/CanonicalReason.swift`](../../AttentionMirror/Core/CanonicalReason.swift) | 13 canonical keys (`bored`, `habit`, `avoidance`, `lonely`, `anxious`, `tired`, `seeking`, …) |
| Free-text → canonical mapping | [`Core/CanonicalTagger.swift`](../../AttentionMirror/Core/CanonicalTagger.swift) | On-device keyword + NaturalLanguage embedding tagging |
| Seed reasons | [`Model/SeedData.swift`](../../AttentionMirror/Model/SeedData.swift) | 6 defaults incl. "Bored", "Got a notification", "Idk" |
| The self-monitoring record | [`Model/Attempt.swift`](../../AttentionMirror/Model/Attempt.swift) | One logged reflection: `outcome` (`opened` vs `attempted`), `reasonId`, `canonicalKey`, `startedAt`, `secondsToDecide` |
| Urge surfing | [`SitWith/SitWithFlow.swift`](../../AttentionMirror/SitWith/SitWithFlow.swift) | A voluntary 60-second pause, always dismissible, no escape-to-app |
| Momentary sampling (EMA/ESM) | [`CheckIns/CheckInModels.swift`](../../AttentionMirror/CheckIns/CheckInModels.swift), [`CheckIns/CheckInView.swift`](../../AttentionMirror/CheckIns/CheckInView.swift) | Body / Hunger / Doomscroll / Mood packs, tap-only, skip is first-class data |
| The mirror (feedback) | [`Mirror/MirrorView.swift`](../../AttentionMirror/Mirror/MirrorView.swift), [`Mirror/Heatmap.swift`](../../AttentionMirror/Mirror/Heatmap.swift), [`Mirror/Sparkline.swift`](../../AttentionMirror/Mirror/Sparkline.swift), [`Mirror/MirrorStats.swift`](../../AttentionMirror/Mirror/MirrorStats.swift) | Attempts-vs-opens, per-reason breakdown, 84-day heatmap, per-reason sparklines |
| In-the-moment stats | [`Reflection/ReflectionStatsView.swift`](../../AttentionMirror/Reflection/ReflectionStatsView.swift) | "You've reached for X *Y* times today" + breakdown, *before* the open decision |
| Narrative reflection | [`Model/JournalEntry.swift`](../../AttentionMirror/Model/JournalEntry.swift), [`Journal/JournalStore.swift`](../../AttentionMirror/Journal/JournalStore.swift), [`Journal/Transcriber.swift`](../../AttentionMirror/Journal/Transcriber.swift) | On-device audio/text journaling + transcription |
| The trigger / JITAI decision point | [`Intents/ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift), [`Reflection/ReflectionRouter.swift`](../../AttentionMirror/Reflection/ReflectionRouter.swift) | Shortcuts automation → App Intent → present reflection at the moment of reaching |
| Loop guard | [`Core/ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift) | 20-second cooldown so the re-trigger doesn't loop |

**Gaps relative to the science** (things the literature supports that we have not
built): there is **no implementation-intention / if-then "plan" path**; the
question is framed as *categorization* (pick a reason) more than *investigation*
(what does the urge feel like?); the "sit with it" timer doesn't yet teach the
**"this will pass"** urge-surfing frame; and nothing yet **mirrors the
reactivity itself** back to the user ("your dismiss rate went up — the question
is working").

```mermaid
flowchart LR
    Cue["Cue<br/>(boredom, notification,<br/>context: couch + phone)"] --> Craving["Craving / impulse<br/>to open the app"]
    Craving --> Reach["Reach: tap the app icon"]
    Reach -.Shortcuts automation.-> Intent["ReflectBeforeOpeningIntent"]
    Intent --> Q["ReflectionView<br/>'Why are you reaching?'"]
    Q --> Gap{{"THE GAP<br/>awareness inserted<br/>between stimulus & response"}}
    Gap -->|Open| Reward["Reward / scroll<br/>(logged: outcome=opened)"]
    Gap -->|Never mind| Backout["Backed out<br/>(logged: outcome=attempted)"]
    Gap -->|Take a pause| Sit["SitWithFlow<br/>(urge surfing)"]
    Sit --> Gap
    Reward --> Mirror["The Mirror<br/>heatmap + sparklines"]
    Backout --> Mirror
    Mirror -.feeds reactivity.-> Cue
```

## External Research

Six traditions, each supporting a different load-bearing claim. Graded by how
directly the evidence applies to *this* app.

### 1. Awareness-based addiction treatment — Brewer (★★★ strong, most on-point)

Judson Brewer's program is the closest scientific analogue to Attention
Mirror's thesis: you change a craving-driven habit not by willpower or blocking,
but by **paying curious attention to the craving itself**. His teaching
mnemonic is **RAIN — Recognize, Accept/Allow, Investigate, Note** — applied
*in the moment* a craving arises ([Wikipedia: Judson Brewer](https://en.wikipedia.org/wiki/Judson_A._Brewer)).

- **Smoking RCT (2011):** mindfulness training vs the American Lung
  Association's *Freedom From Smoking* in 88 smokers. The mindfulness group hit
  **~31% abstinence at follow-up vs ~6%** — roughly **5× the gold standard** at
  the 4-month point ([Brewer et al. 2011, PubMed](https://pubmed.ncbi.nlm.nih.gov/21723049/)).
- **App RCT ("Craving to Quit", 2018+):** a smartphone version delivered the
  awareness training; a later analysis found a **mechanistic link** — reductions
  in **brain reactivity to smoking cues (posterior cingulate)** tracked
  reductions in smoking, and this was **specific to the mindfulness app**, not
  the control quit app ([PMC: Craving to Quit RCT](https://pmc.ncbi.nlm.nih.gov/articles/PMC7297096/)).

The mechanism Brewer proposes: habits run on a **trigger → behavior → reward**
loop; bringing awareness to the *actual felt reward* ("what do I get from this
scroll, really?") updates its subjective value and **disenchants** the habit.
This is precisely the lever Attention Mirror pulls — except our "reward" probe is
the per-reason mirror over time rather than an in-session body scan.

### 2. Urge surfing & MBRP — Marlatt (★★☆ strong theory, mixed on acute craving)

Alan Marlatt's **Mindfulness-Based Relapse Prevention (MBRP)** introduced
**urge surfing**: rather than wrestle a craving, you observe it like a wave —
it rises, **peaks (~20–30 min), and subsides** — building the felt knowledge
that *you can have an urge without obeying it*
([PositivePsychology](https://positivepsychology.com/urge-surfing/),
[urgesurfing.com history](https://urgesurfing.com/history/)).

- A systematic synthesis found MBRP improves coping and affects underlying
  factors of substance use disorder
  ([PMC: MBRP mechanisms](https://pmc.ncbi.nlm.nih.gov/articles/PMC5441879/),
  [PMC: MBRP naturalistic](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9567496/)).
- **Caveat for honesty:** at least one experimental study found mindfulness did
  *not* reduce *acute* cue-elicited craving in the moment
  ([PMC: cue-elicited alcohol craving](https://pmc.ncbi.nlm.nih.gov/articles/PMC4123821/)).
  The benefit is more about **changing the relationship to the urge** (acting
  *with* awareness) than instantly dissolving it. A related finding: **"acting
  without awareness" mediates the path from negative affect to craving** —
  i.e., autopilot is the danger, and awareness is the antidote
  ([PMC: disrupting the path to craving](https://pmc.ncbi.nlm.nih.gov/articles/PMC7394723/)).

This is the direct scientific charter for [`SitWith/SitWithFlow.swift`](../../AttentionMirror/SitWith/SitWithFlow.swift)
— but it tells us the timer should *teach the wave*, not just count down.

### 3. Self-monitoring reactivity — "that which is measured improves" (★★★ strong)

The behavior-change finding most central to the **mirror**: simply **observing
and recording** a behavior changes its frequency. This is *reactivity*, and it is
the mechanism on which self-monitoring interventions rest.

- Reviews describe self-monitoring as producing behavior change because the act
  of recording yields **feedback → self-evaluation against a standard →
  self-regulation** ([OpenAccessPub: "That Which is Measured Improves"](https://openaccesspub.org/behavior-therapy-and-mental-health/article/386),
  [ScienceDirect: Self-Monitoring](https://www.sciencedirect.com/topics/psychology/self-monitoring)).
- Theoretical accounts converge on three ingredients: a **desire to change**, a
  **standard/goal**, and a **means of measuring** progress
  ([ResearchGate: Theoretical Explanations for Reactivity](https://www.researchgate.net/publication/247719763_Theoretical_Explanations_for_Reactivity_in_Self-Monitoring)).
- Reactivity is well-documented enough that it's treated as a **confound** to
  control for in clinical trials — which is exactly why it's a *feature* for us
  ([PMC: Measurement Reactivity in an RCT](https://pmc.ncbi.nlm.nih.gov/articles/PMC5241226/)).
- This is the same family as **EMA/ESM** already cited in
  [0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md): repeated
  momentary measurement minimizes recall bias *and* changes behavior.

Attention Mirror's [`Attempt`](../../AttentionMirror/Model/Attempt.swift) log,
[`MirrorView`](../../AttentionMirror/Mirror/MirrorView.swift), and the
"you've reached *Y* times today" line in
[`ReflectionStatsView`](../../AttentionMirror/Reflection/ReflectionStatsView.swift)
*are* a self-monitoring + feedback instrument. The science says this alone — even
with no blocking — should move the needle.

### 4. The exact UX, field-tested — *one sec* / design frictions (★★★ strong, real-world)

The most ecologically valid evidence for Attention Mirror's interaction pattern.

- **PNAS 2023, *one sec*:** intercept an app open with (a) a short **deliberation
  message**, (b) **brief friction** (a ~10s breathing/animation delay), and (c)
  an easy **dismiss** option. Across **280 participants over 6 weeks**: **36% of
  intercepted attempts were abandoned** after the intervention, and target-app
  open attempts fell **~37%** from week 1
  ([PNAS](https://www.pnas.org/doi/10.1073/pnas.2213114120),
  [PubMed](https://pubmed.ncbi.nlm.nih.gov/36795756/)).
- **CHI 2024 longitudinal (1,039 users, ~13.4 weeks):** short design frictions
  durably reduced opening attempts and produced **more intentional openings over
  time** — not just a novelty dip
  ([ACM CHI 2024](https://dl.acm.org/doi/10.1145/3613904.3642370)).
- **JMIR 2026, *Wellspent* RCT:** a self-regulation-focused intervention app for
  social media reached similar conclusions about promoting intentional use
  ([JMIR mHealth](https://mhealth.jmir.org/2026/1/e56824)).

0001 already used the *one sec* "dismiss is the strongest lever" finding to
justify the **non-blocking, easy-exit** design. The added nuance here: the
**deliberation prompt** (the message making you think about *what* you're doing)
is itself causal — which validates that Attention Mirror's *question* is not
merely a delay dressed up, it's the active ingredient.

### 5. Turning "why" into "what next" — implementation intentions (★★★ strong, underused by us)

The single biggest *missed* opportunity in the current product. **Implementation
intentions** (Gollwitzer) are **if-then plans**: *"If situation Y arises, then
I'll do Z."* They work by **pre-delegating** the response to a situational cue, so
action initiation becomes automatic.

- **Gollwitzer & Sheeran (2006):** meta-analysis of **94 studies, 8,000+
  participants** → **medium-to-large effect, d ≈ 0.65** on goal attainment
  ([PMC: physiological correlates / meta-analysis context](https://pmc.ncbi.nlm.nih.gov/articles/PMC4500900/)).
- A **2024 meta-analysis (642 tests)** confirms robust effects (≈ .27–.66) and
  that effects are **largest with a genuine if-then format**, high motivation, and
  rehearsal ([Tandfonline: When and How of Planning](https://www.tandfonline.com/doi/abs/10.1080/10463283.2024.2334563)).
- Pairing it with **mental contrasting (WOOP: Wish-Outcome-Obstacle-Plan)**
  amplifies goal attainment ([Frontiers: MCII meta-analysis](https://www.frontiersin.org/journals/psychology/articles/10.3389/fpsyg.2021.565202/full)).
- Specific to our domain: forming implementation intentions reduces **alcohol
  consumption** in a meta-analysis
  ([PMC: II & alcohol](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10087331/)).

Attention Mirror surfaces the *cue* ("you reach for Instagram when bored") but
never closes the loop into a *plan* ("…so when I'm bored, I'll text a friend
instead"). The reason taxonomy in
[`CanonicalReason.swift`](../../AttentionMirror/Core/CanonicalReason.swift) is the
perfect raw material for auto-suggesting if-then plans.

### 6. The free win, and the soft factors — question-behavior effect, MI, SDT, habit theory

- **Question-behavior effect / mere-measurement (★☆☆ small but free):** simply
  *asking* someone about their intention shifts later behavior. The original
  self-prophecy demo (Sherman 1980) and meta-analyses show a **small but real**
  effect (SMD ≈ 0.09–0.14)
  ([Tandfonline: QBE review & meta-analysis](https://www.tandfonline.com/doi/full/10.1080/10463283.2016.1245940),
  [PMC: asking intention questions](https://pmc.ncbi.nlm.nih.gov/articles/PMC4931712/)).
  Attention Mirror gets this *for free* on every reflection — but it's small, so
  don't oversell it; it's a tailwind, not the engine.
- **Motivational Interviewing + Self-Determination Theory (★★☆ for *tone*):**
  MI elicits **change talk**, which from an SDT lens is the user shifting from an
  **external to an internal locus** of motivation — the kind that produces
  *durable* change. The practical rule: be **autonomy-supportive and
  non-judgmental**, never coercive
  ([PMC: MI moving from why to how](https://pmc.ncbi.nlm.nih.gov/articles/PMC3330017/),
  [Springer: SDT + MI complementarity](https://link.springer.com/article/10.1186/1479-5868-9-18)).
  This is the scientific basis for the app's **"no judgment, no agenda"** stance —
  and a warning that any nagging/streak/shame mechanic would be **counterproductive**.
- **Habit theory — Wendy Wood (★★☆ for *framing*):** habits are
  **context → response** associations that fire automatically; the "automatic
  self" doesn't consult goals. **Disrupting the context cue** hands control back
  to the "intentional self" ([USC/Wood & Rünger 2016 review](https://dornsife.usc.edu/wendy-wood/wp-content/uploads/sites/183/2023/10/wood.runger.2016.pdf),
  [Shortform: Good Habits, Bad Habits](https://www.shortform.com/blog/good-habits-bad-habits-book/)).
  The Shortcuts-triggered reflection *is* a context disruptor: it interrupts the
  icon-tap → app-open association and re-inserts the intentional self.
- **JITAI (★★☆ for *architecture*):** "Just-In-Time Adaptive Interventions"
  deliver support **at the moment of need and receptivity**, governed by
  **decision rules** ([Annual Reviews: JITAI](https://www.annualreviews.org/content/journals/10.1146/annurev-psych-121024-044244),
  [PMC: JITAI meta-analysis](https://pmc.ncbi.nlm.nih.gov/articles/PMC12481328/)).
  [`ReflectBeforeOpeningIntent`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift)
  is a hand-built JITAI: the *state of vulnerability* (reaching for the app) is the
  trigger, and the decision rule lives in
  [`ReflectCooldown`](../../AttentionMirror/Core/ReflectCooldown.swift).

### Evidence strength at a glance

```mermaid
flowchart TB
    subgraph Strong["★★★ Strong / directly applicable"]
        A1["Self-monitoring reactivity<br/>→ the Mirror"]
        A2["one sec field RCT (PNAS/CHI)<br/>→ the whole interaction"]
        A3["Implementation intentions d≈0.65<br/>→ NOT YET BUILT"]
        A4["Brewer awareness RCTs<br/>→ the question + sit-with"]
    end
    subgraph Medium["★★☆ Solid theory / framing"]
        B1["Urge surfing / MBRP<br/>→ sit-with timer"]
        B2["MI + SDT (autonomy, non-judgment)<br/>→ copy & tone"]
        B3["Wendy Wood habit theory<br/>→ context disruption"]
        B4["JITAI architecture<br/>→ the trigger"]
    end
    subgraph Weak["★☆☆ Real but small"]
        C1["Question-behavior effect<br/>→ free tailwind"]
    end
```

## Key Findings

1. **Awareness, not blocking, is the validated lever.** Every tradition above —
   Brewer, Marlatt, *one sec*, MI/SDT — converges on the same counterintuitive
   point: **interrupting autopilot with attention** beats willpower-based
   blocking, and **coercion backfires**. The app's non-blocking ethos is not a
   compromise; it's the evidence-based choice.
2. **"Acting without awareness" is the actual disease.** The mediation finding —
   autopilot links negative affect to craving — means the app's job is precisely
   to **break autopilot**, which it does by inserting a conscious choice point.
3. **The mirror is an intervention, not a dashboard.** Reactivity research says
   measurement *itself* changes behavior. We should treat the heatmap/sparklines
   as a therapeutic surface, not analytics.
4. **We're leaving the biggest effect on the table.** Implementation intentions
   (d ≈ 0.65) are the strongest, most actionable mechanism, and we have the raw
   material (canonical reasons) but no plan-building UX.
5. **Effects compound but are individually modest.** No single mechanism is a
   silver bullet (QBE is tiny; acute-craving mindfulness is mixed). The product's
   strength is the **stack**: six modest, independent levers on the same loop.
6. **Tone is a mechanism, not decoration.** SDT/MI say autonomy-support and
   non-judgment drive *durable* (internalized) change; shame/streaks drive
   *brittle* (external) compliance. The copy is doing scientific work.

## Options And Tradeoffs

How aggressively should Attention Mirror lean into "make the user reflect"? Three
postures, mapped to the science:

| Option | Description | Science fit | Risk |
|---|---|---|---|
| **A. Minimal — keep the single question** | Status quo: one question, easy exit, the mirror. Add nothing. | Strong (QBE + reactivity + *one sec* are all already engaged) | Leaves the d≈0.65 implementation-intention effect unused; "sit with it" stays a dumb timer |
| **B. Deepen the reflection (recommended)** | Reframe the question as *investigation* not *categorization*; teach urge-surfing in "sit with it"; add an **optional** if-then plan path; mirror the reactivity back | Best overall — engages all six mechanisms; stays non-blocking | More UI; must keep optional so it doesn't add friction/guilt (violating SDT) |
| **C. Maximal — guided program / streaks / nudges** | Daily mindfulness modules, goals, streaks, push nudges to reflect | Borrows Brewer's *content* but risks SDT/MI violation | High: streaks/nudges are **externally controlling**, which the literature says undermines internalized change and can backfire; also contradicts [`README.md`](../../README.md)'s anti-lockout promise |

The tension is **depth vs. friction**. *one sec* and SDT both warn that more
friction/coercion has diminishing or negative returns. So the design rule is:
**deepen the reflection for those who opt in, never impose it.**

```mermaid
flowchart LR
    subgraph Now["Today"]
        Q1["Pick a reason"] --> D1{Open / Never mind}
    end
    subgraph Proposed["Option B"]
        Q2["What's the pull?<br/>(investigate, not just label)"] --> Stats["Mirror it back<br/>'4th time today, usually bored'"]
        Stats --> D2{Open / Sit / Never mind}
        D2 -->|Sit| Surf["Urge surf:<br/>'this usually passes in a few min'"]
        D2 -->|Optional| Plan["If-then plan:<br/>'next time I'm bored I'll ___'"]
        Surf --> D2
    end
    Now -.evolve.-> Proposed
```

## Recommendation

**Adopt Option B: deepen the reflection, keep it optional, and make the mirror a
therapeutic feedback loop — engineering all six mechanisms explicitly.**
Concretely:

1. **Reframe the question from labeling to *investigating* (Brewer/RAIN).**
   Keep the fast reason-tap for low-friction days, but offer a one-tap "go
   deeper" that asks *what the pull feels like right now* (body/emotion), routed
   into the existing journaling path
   ([`JournalEntry`](../../AttentionMirror/Model/JournalEntry.swift)). The reasons
   in [`CanonicalReason.swift`](../../AttentionMirror/Core/CanonicalReason.swift)
   (`anxious`, `lonely`, `avoidance`, `tired`) already point at felt states —
   lean into them.
2. **Turn "sit with it" into real urge surfing (Marlatt).** Add normalizing,
   wave-framed copy to [`SitWithFlow`](../../AttentionMirror/SitWith/SitWithFlow.swift):
   *"Urges rise and pass. Most fade within a few minutes — let's watch this one."*
   Show the urge as a cresting-and-falling curve, not a countdown. Log whether the
   user opened or left **after** sitting — that's a clean reactivity signal.
3. **Add an optional implementation-intention ("WOOP") path (Gollwitzer) — the
   highest-value new feature.** When the mirror detects a dominant reason for an
   app (e.g. `bored` → Instagram), offer to set an if-then plan:
   *"If I reach for Instagram because I'm bored, then I'll ___."* Store it on the
   `Target`/`Reason` and **resurface it at the next matching reflection**. This is
   the d≈0.65 lever; it's currently absent.
4. **Make the mirror reflect the *reactivity itself*, not just counts.** Add a
   line to [`MirrorView`](../../AttentionMirror/Mirror/MirrorView.swift):
   *"You backed out 28% of the time this week, up from 12% — the pause is
   working."* This closes the self-monitoring feedback loop the reactivity
   literature requires (standard + measurement + progress).
5. **Audit every string for autonomy-support (SDT/MI).** No streaks, no "you
   failed," no guilt. Use change-talk-eliciting, neutral phrasing. This is a
   *mechanism*, and it's also cheap.
6. **Treat the app as its own n-of-1 experiment.** The `Attempt` log already
   captures `outcome`, `canonicalKey`, and `secondsToDecide`. Compute and (gently)
   show per-user trends so the science is *visible to the user as their own
   data* — which is itself the reactive feedback.

This keeps the README's promise (non-blocking, on-device, no shame) while moving
from "one validated mechanism" to "a deliberately stacked six."

## Example Code

Sketches only — illustrate the seams, not production code.

**1. An if-then plan attached to a reason (new model, SwiftData):**

```swift
// Model/IfThenPlan.swift  — implementation-intention storage (Gollwitzer)
@Model
final class IfThenPlan {
    var id: UUID = UUID()
    var targetId: UUID            // which app
    var canonicalKey: String      // the cue, e.g. "bored" (from CanonicalReason)
    var alternative: String       // the "then": what I'll do instead
    var createdAt: Date = .now
    var timesShown: Int = 0       // resurfacing count → rehearsal (boosts effect)

    init(targetId: UUID, canonicalKey: String, alternative: String) {
        self.targetId = targetId
        self.canonicalKey = canonicalKey
        self.alternative = alternative
    }
}
```

**2. Surfacing the plan when the matching cue recurs** (in `ReflectionStatsView`
after a reason is chosen):

```swift
// If the user has a plan for this cue, gently remind them of their own words.
if let plan = planStore.plan(for: target.id, canonicalKey: chosen.canonicalKey) {
    PlanReminderCard(text: "You said: when you're \(chosen.label.lowercased()), "
                         + "you'd \(plan.alternative).")
        .onAppear { plan.timesShown += 1 }   // rehearsal strengthens the II effect
}
```

**3. Reflecting reactivity back** (a computed line for `MirrorView`, built on the
existing [`MirrorStats`](../../AttentionMirror/Mirror/MirrorStats.swift) helpers):

```swift
// "The pause is working" — surfaces self-monitoring reactivity to the user.
extension MirrorStats {
    /// Backed-out share this week vs the prior week, for one target.
    static func backoutTrend(for target: Target, in ctx: ModelContext) -> (now: Double, prev: Double)? {
        let weekly = weeklyOutcomeRatios(target: target, weeks: 2, in: ctx)   // [(opened, attempted)]
        guard weekly.count == 2 else { return nil }
        func backoutRate(_ w: (opened: Int, attempted: Int)) -> Double {
            let total = w.opened + w.attempted
            return total == 0 ? 0 : Double(w.attempted) / Double(total)
        }
        return (backoutRate(weekly[1]), backoutRate(weekly[0]))
    }
}
```

**4. Urge-surfing copy + a curve, not a countdown** (in `SitWithFlow`):

```swift
// Reframe the pause as observing a wave that peaks and passes (Marlatt).
Text("Urges rise and fall. Most pass within a few minutes.")
    .font(.callout).foregroundStyle(.secondary)
UrgeWave(progress: elapsed / total)   // a cresting-then-falling curve, not a bar
```

## Risks And Open Questions

- **Don't overclaim.** There is no RCT of *Attention Mirror specifically*. We are
  composing validated mechanisms; we should say exactly that in any marketing /
  research-blog copy ([0008](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)),
  not imply a proven cure.
- **Reactivity can fade.** Some self-monitoring reactivity decays as novelty
  wears off; the *one sec* CHI study is reassuring (effects persisted ~13 weeks)
  but long-term durability for *our* exact design is unknown. Mitigation: vary the
  question, surface fresh mirror insights.
- **Acute-craving mindfulness is mixed.** The "sit with it" timer may *not*
  reliably reduce the craving in the moment; its value is teaching *acting with
  awareness*. Copy should promise the latter, not "the urge will vanish."
- **Friction vs. autonomy.** Adding the "go deeper" / plan steps risks turning a
  frictionless tool into a chore — which SDT says undermines internalized
  motivation. **Everything beyond the single question must be opt-in.**
- **Selection / motivation confound.** Implementation intentions work best for the
  *already motivated* (the 642-test meta-analysis). People who install Attention
  Mirror are self-selected and motivated — good for efficacy, but means we can't
  generalize to the unmotivated.
- **Measurement *is* the intervention — and the confound.** Because the mirror
  changes behavior, we can never cleanly separate "the app works" from "being
  watched works." For honest self-research that's fine (it's the same thing for
  the user), but it complicates any future controlled claim.
- **Open question:** Should the deeper reflection be the default for new users
  (stronger dose, more friction) or strictly opt-in (lower friction, weaker dose)?
  This is an A/B test, and ties to [0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)'s
  force-vs-skip tension.

## Implementation Checklist

- [ ] Reframe `ReflectionView` to offer an optional "go deeper" investigation
      step (felt state / body), routing into `JournalEntry`.
- [ ] Add **urge-surfing framing** to `SitWithFlow`: "rises and passes" copy + a
      cresting-then-falling `UrgeWave` curve replacing the bare countdown.
- [ ] Log a distinct outcome/flag when the user **sits then leaves** vs **sits
      then opens** (clean reactivity signal in `Attempt`).
- [ ] New `IfThenPlan` SwiftData model + a `PlanStore` keyed by
      `(targetId, canonicalKey)`.
- [ ] Plan-builder UI: offer to set an if-then plan when the mirror detects a
      dominant reason for an app; pre-fill from `CanonicalReason`.
- [ ] Resurface the matching plan in `ReflectionStatsView` and increment
      `timesShown` (rehearsal).
- [ ] Add `MirrorStats.backoutTrend(...)` + a "the pause is working" line in
      `MirrorView` (reactivity feedback).
- [ ] Copy audit pass for **autonomy-support / non-judgment** (SDT/MI): remove any
      coercive, shaming, or streak-like language across reflection, mirror, and
      check-in surfaces.
- [ ] Add a short, honest "how this works / the science" surface in-app that links
      the mechanism to the user's own data (and cite, don't overclaim).

## Validation Checklist

- [ ] **Reactivity shows up in the data:** across a cohort (or the dev's own
      n-of-1), backed-out share (`outcome == attempted`) rises over the first
      weeks of use — the *one sec* ~36% abandon benchmark is the sanity check.
- [ ] **Plans change behavior:** for users who set an `IfThenPlan`, the targeted
      `(app, canonicalKey)` open rate drops vs their own pre-plan baseline.
- [ ] **Sit-with works as urge surfing:** a meaningful share of "sit then leave"
      events occur, and median `secondsToDecide` after sitting exceeds the wave
      framing's promise (i.e., people actually wait it out).
- [ ] **No backfire from depth:** opt-in deeper reflection does *not* reduce
      overall retention / daily reflections vs the minimal flow (guards the
      friction/autonomy risk).
- [ ] **Tone holds:** copy review confirms zero shame/streak/coercion language;
      user-research sentiment stays "supportive, not nagging."
- [ ] **Claims are calibrated:** any public/research-blog copy states "composed
      from validated mechanisms," never "clinically proven," and links to the
      primary sources below.

## References

**Awareness-based addiction treatment (Brewer)**
- [Craving to Quit RCT — smartphone mindfulness for smoking cessation (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC7297096/)
- [Brewer et al. 2011 — Mindfulness training for smoking cessation, RCT (PubMed)](https://pubmed.ncbi.nlm.nih.gov/21723049/)
- [Judson A. Brewer — overview (Wikipedia)](https://en.wikipedia.org/wiki/Judson_A._Brewer)

**Urge surfing / MBRP (Marlatt)**
- [Urge Surfing: How Riding the Wave Breaks Bad Habits (PositivePsychology)](https://positivepsychology.com/urge-surfing/)
- [MBRP — theoretical models & hypothesized mechanisms (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC5441879/)
- [Disrupting the path to craving: acting without awareness as mediator (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC7394723/)
- [Mindfulness for cue-elicited alcohol craving — mixed acute findings (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC4123821/)

**Self-monitoring reactivity**
- ["That Which is Measured Improves" — review of self-monitoring (OpenAccessPub)](https://openaccesspub.org/behavior-therapy-and-mental-health/article/386)
- [Theoretical Explanations for Reactivity in Self-Monitoring (ResearchGate)](https://www.researchgate.net/publication/247719763_Theoretical_Explanations_for_Reactivity_in_Self-Monitoring)
- [Measurement reactivity in an RCT (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC5241226/)

**The interaction pattern, field-tested**
- [one sec — directing smartphone use through self-nudging (PNAS 2023)](https://www.pnas.org/doi/10.1073/pnas.2213114120)
- [one sec (PubMed)](https://pubmed.ncbi.nlm.nih.gov/36795756/)
- [Longitudinal in-the-wild design frictions (CHI 2024)](https://dl.acm.org/doi/10.1145/3613904.3642370)
- [Wellspent — self-regulated social media use RCT (JMIR mHealth 2026)](https://mhealth.jmir.org/2026/1/e56824)

**Implementation intentions / planning**
- [The When and How of Planning — 642-test meta-analysis (Tandfonline)](https://www.tandfonline.com/doi/abs/10.1080/10463283.2024.2334563)
- [Implementation intentions — physiological correlates & meta-analytic context (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC4500900/)
- [Mental contrasting with implementation intentions (WOOP) meta-analysis (Frontiers)](https://www.frontiersin.org/journals/psychology/articles/10.3389/fpsyg.2021.565202/full)
- [Implementation intentions & alcohol consumption meta-analysis (PMC)](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10087331/)

**Question-behavior effect**
- [The question-behaviour effect — review & meta-analysis (Tandfonline)](https://www.tandfonline.com/doi/full/10.1080/10463283.2016.1245940)
- [Impact of asking intention/self-prediction questions — meta-analysis (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC4931712/)

**Motivational interviewing & self-determination theory**
- [MI: moving from why to how with autonomy support (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC3330017/)
- [SDT — application to health behavior, complementarity with MI (Springer)](https://link.springer.com/article/10.1186/1479-5868-9-18)

**Habit theory & JITAI architecture**
- [Wood & Rünger 2016 — Psychology of Habit review (USC, PDF)](https://dornsife.usc.edu/wendy-wood/wp-content/uploads/sites/183/2023/10/wood.runger.2016.pdf)
- [Good Habits, Bad Habits — overview (Shortform)](https://www.shortform.com/blog/good-habits-bad-habits-book/)
- [Just-in-Time Adaptive Interventions: where are we now (Annual Reviews)](https://www.annualreviews.org/content/journals/10.1146/annurev-psych-121024-044244)
- [JITAI for mental health — systematic review & meta-analysis (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC12481328/)

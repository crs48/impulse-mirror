# Attention Mirror — Research Blog & Data Journalism

> **Status:** Exploration. A public blog publishing research about how people
> spend their attention and feel about interventions — "spicy but just data," in
> the spirit of **OkCupid's OkTrends** and **Aella's *Knowingless***. This is an
> acquisition / authority / moat engine that feeds
> [0006 — Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md) and
> [0007 — Viral Distribution](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md) — but it
> collides directly with the **local‑first, on‑device, NSFW‑is‑radioactive**
> commitments of [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)/[0002](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md),
> so reconciling those is the heart of this doc.

> **Implemented (in-app parts, this pass):** opt-in consent, on-device surveys + de-identified responses, and the eligibility hard-gate. Deferred / out of app scope: the blog, the backend, representative-panel calibration, and telemetry.

## Problem Statement

We could publish genuinely interesting research: how people use their devices,
where their attention goes, *why* they open what they open, and how they feel
about different interventions. Done well, this is **content that spreads, builds
authority, creates a data moat, and reinforces the product's thesis** (bringing
awareness to attention). The references are explicit:

- **OkTrends** — OkCupid's legendary data‑journalism blog, mining first‑party
  behavioral data into "revealing truths" with strong prose and charts.
- **Aella / *Knowingless*** — large self‑selected internet **surveys** on spicy
  topics (sex, kink, cheating), published with unusually rigorous transparency
  about selection bias. "Spicy, but also kind of just data."

The collision: every prior doc promised the product's data is **private,
on‑device, with no backend in v1**, and that **NSFW/sensitive data (0002) never
leaves the device and is never aggregated.** A research blog *requires* data to
leave the device and be analyzed centrally. So the real question isn't "what's
interesting to publish?" — it's **"how do we run a data‑journalism operation
without betraying the privacy that makes the product trustworthy in the first
place?"**

## Executive Summary

- **Two prior‑art models, and they have very different risk profiles:**
  - **OkTrends model (passive behavioral mining).** Powerful because OkCupid had
    "data points no other website has an excuse to collect," and Rudder's
    storytelling turned charts into national news ([CJR: OkCupid & data journalism](https://archives.cjr.org/data_points/okcupid_data_journalism.php),
    [US News: OkTrends](https://www.usnews.com/news/blogs/data-mine/2014/07/29/okcupids-data-blog-is-both-nsfw-and-completely-entertaining)).
    For us this means the **opt‑in aggregate telemetry** from 0007 — real privacy
    risk, NSFW excluded, hardest to do right.
  - **Aella model (explicit opt‑in surveys).** People *knowingly* answer a survey
    for publication — consent is unambiguous, there's no surveillance, and spicy
    topics are fair game *with* informed participation. Aella pairs this with
    sophisticated **selection‑bias accounting** (she even buys representative
    panels to quantify her skew) ([Aella: selection bias](https://aella.substack.com/p/how-much-did-selection-bias-impact),
    [kink survey methodology](https://aella.substack.com/p/my-kink-survey-design-methodology)).
- **Recommendation: lead with the Aella survey model; treat OkTrends‑style
  telemetry as a deferred, heavily‑gated secondary stream.** Explicit surveys give
  ~all the compelling, spicy, shareable content with dramatically cleaner ethics —
  and can recruit beyond app users (helping sample diversity).
- **Keep two pipelines rigorously separate.** The **product pipeline** (on‑device,
  private, includes NSFW) stays sacrosanct and untouched. The **research
  pipeline** is a *separate, additive, opt‑in, consented, de‑identified,
  aggregate, NSFW‑excluded* stream. They must never be the same stream — "we mine
  everyone's private logs" is exactly what we will **not** do.
- **The methodology IS the brand.** OkTrends earned authority through honesty;
  Aella earns it through transparent bias accounting. For an app whose trust *is*
  the product, **rigor (consent, de‑identification, published methodology,
  triangulating self‑selected vs. representative samples) is non‑negotiable** —
  and it's what makes the content credible enough to spread.
- **Voice = the product's voice.** Non‑judgmental, curious, data‑forward, never
  moralizing (0002/0005 ethos). "Spicy but just data" works *because* it isn't
  preachy.
- **Publish on Substack to start** (Aella's actual platform): zero infra, an owned
  email list, optional paid tier (a second revenue line + research‑supporter
  tier), with charts in the 0005 visual language. Migrate to owned (Ghost/Astro)
  later if needed.

## Current State In The Repository

Still pre‑code; this builds on and is constrained by:

- **0002's `isSensitive` / privacy modes** — the hard gate; **no NSFW behavioral
  data ever enters the research pipeline.**
- **0007's aggregation design** — opt‑in, k‑anonymity + differential privacy,
  aggregate‑only ([0007 §aggregation](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md));
  the OkTrends‑style stream reuses exactly this, and 0007 already recommends
  deferring it to v2. This doc inherits that posture.
- **0004's check‑in UI** — the tap‑based, low‑friction survey UI can be reused for
  **in‑app research surveys** (a different, clearly‑labeled, consented surface).
- **0005's charts** — the heatmap/sparkline visual language becomes the blog's
  house chart style.
- **0006/0007** — the blog is top‑of‑funnel content marketing feeding the paywall
  funnel and the viral loop.
- [`README.md`](../../README.md) "local‑first, no account, no backend in v1" — the
  research pipeline is the deliberate, *opt‑in* exception, kept separate.

Proposed additions:

```
AttentionMirror/
  Research/
    Consent/        # granular opt-in (surveys vs telemetry), withdrawal, deletion
    Surveys/        # in-app survey runner (reuses 0004 UI), funnel questions
    Contribute/     # de-identified submit; NSFW-excluded; k-anon + DP for telemetry
research-site/      # the blog (Substack to start; or Ghost/Astro later)
```

## External Research

### OkTrends — what made it work (and what killed it)

- **Unique first‑party data + storytelling.** "OkCupid gets data points that no
  other website has an excuse to collect"; Rudder's "lively, clear prose made
  heady concepts understandable and transformed charts into revealing truths."
  Legendary posts (the 80/20 attractiveness study; racial messaging bias) made
  national news and became the book *Dataclysm*
  ([CJR](https://archives.cjr.org/data_points/okcupid_data_journalism.php),
  [WUSTL: digging into big data](https://publichealth.wustl.edu/okcupid-digging-big-data/)).
- **How it died:** after Match Group acquired OkCupid, OkTrends decayed into
  listicle content marketing. Lesson: it needs genuine editorial commitment, not a
  content‑mill afterthought.
- **Caveat:** OkCupid also drew **ethics backlash** for "experiments on users."
  For a trust‑first app, that's the cautionary tale.

### Aella / *Knowingless* — spicy survey data, done transparently

- **Explicit surveys** on sensitive topics, with **two‑part funnel questions**
  ("are you into X? → how much?") to handle spiciness gracefully
  ([kink survey methodology](https://aella.substack.com/p/my-kink-survey-design-methodology)).
- **Rigorous selection‑bias honesty:** she states her audience skews male/STEM/
  sex‑positive/poly, and **buys representative samples (Positly)** to *quantify*
  the deviation from the general population ([selection bias](https://aella.substack.com/p/how-much-did-selection-bias-impact)).
- **Lesson:** spicy data is credible and shareable *if* you are transparent about
  bias and design sensitive questions carefully — and consent is unambiguous
  because people knowingly take the survey.

### Selection bias — the methodological core

- Self‑selected samples (app downloaders, survey volunteers) are **not
  representative** ([Wikipedia: self‑selection bias](https://en.wikipedia.org/wiki/Self-selection_bias),
  [QuestionPro](https://www.questionpro.com/blog/self-selection-bias/)). The
  honest move (per Aella, and per [Astral Codex Ten: selection bias is a fact of
  life](https://www.astralcodexten.com/p/selection-bias-is-a-fact-of-life)) is to
  **name it, bound it, and triangulate** — not to pretend it away.

### Consent, GDPR, IRB

- **Informed consent** = subjects know the risks, safeguards, and rights,
  **including the right to withdraw at any time** ([UCSF IRB: GDPR](https://irb.ucsf.edu/gdpr)).
- **GDPR secondary use:** repurposing product data for research needs a lawful
  basis and prior disclosure; EEA transfers need justification ([Tufts: GDPR
  research FAQ](https://viceprovost.tufts.edu/policies-forms-guides/gdpr-research-faqs)).
- **IRB:** de‑identified aggregate data often falls outside IRB review; identified
  sensitive data does not ([UVA: secondary use of existing data](https://hrpp.research.virginia.edu/teams/irb-sbs/researcher-guide-irb-sbs/secondary-use-existing-data)).
- **Meta‑consent** for future research use can be collected in‑app (proof of
  concept exists) — a clean pattern for granular, revisable opt‑in
  ([Danish meta‑consent study](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC5558710/)).

## Key Findings

1. **Surveys beat surveillance for this app.** The Aella model (explicit opt‑in
   surveys) yields spicy, shareable, *consented* data without mining anyone's
   private behavioral logs — far better ethics, and it can recruit non‑users too.
2. **Two pipelines, never merged.** Product data (on‑device, private, NSFW) and
   research data (opt‑in, consented, de‑identified, NSFW‑excluded, aggregate) are
   architecturally separate. This separation is the whole trust story.
3. **NSFW behavioral data is permanently out of scope** for research. Spicy
   *survey* topics, knowingly answered, are fine; mining the product's NSFW logs
   is never fine.
4. **Methodological rigor is the moat and the brand.** Transparent bias
   accounting + triangulation (buy a representative panel like Aella) is what
   turns "fun charts" into credible, link‑worthy data journalism.
5. **Storytelling is the product, not the data dump.** OkTrends won on prose +
   charts. Reuse 0005's visual language for a consistent house style.
6. **It's a real editorial operation, not a side gig.** OkTrends decayed when it
   stopped being a genuine commitment. Budget the writing/analysis effort.
7. **Strategic flywheel.** Blog → authority + SEO + shares → installs → (more
   consented data + Pro conversions) → more content. Feeds 0006/0007 directly.

## Options And Tradeoffs

### The two pipelines (the central architecture)

```mermaid
flowchart TB
    subgraph P["PRODUCT pipeline — sacrosanct, unchanged"]
      direction TB
      PD[(On-device data: reasons, sessions, NSFW 0002)]
      PD --> Mirror[the private mirror, never leaves device]
    end
    subgraph R["RESEARCH pipeline — opt-in, additive, separate"]
      direction TB
      C{Explicit consent?}
      C -->|no| Nothing[nothing contributed]
      C -->|yes, surveys| S[knowingly-answered survey responses]
      C -->|yes, telemetry v2| T["de-identified aggregates\n(k-anon + DP, NSFW excluded)"]
      S --> Pub[(research dataset)]
      T --> Pub
      Pub --> Blog[blog posts / charts]
    end
    PD -. "NEVER auto-flows" .-x R
    style P fill:#eef,stroke:#558
    style R fill:#d6f5d6,stroke:#2e7d32
    style Nothing fill:#f5f5f5,stroke:#999
```

### Sourcing model: surveys vs. telemetry

| Dimension | **Surveys (Aella) — recommend primary** | **Telemetry (OkTrends) — defer** |
|---|---|---|
| Consent clarity | ✅ explicit, per‑survey | ⚠️ broad opt‑in, easy to over‑claim |
| Privacy risk | low (no behavioral surveillance) | higher (needs k‑anon + DP) |
| Spicy topics | ✅ knowingly answered | ❌ never from NSFW logs |
| Sample reach | app users **+ web/recruited** | app users only |
| Effort | survey design + analysis | privacy engineering + analysis |
| Selection bias | self‑selected (nameable, triangulate) | self‑selected (app downloaders) |
| Backend needed | minimal (survey store) | full DP aggregation (0007) |

### Where the blog lives

| Platform | Pros | Cons | Verdict |
|---|---|---|---|
| **Substack (recommend start)** | zero infra, owned email list, paid tier, Aella's platform | less design control, Substack brand | **Start here** |
| Ghost (self‑host/Pro) | owned, newsletter, full control | infra/cost | migrate target |
| Astro/static | owned, matches dev stack, fast, free | build the newsletter/subscribe yourself | owned alt |
| Medium | reach | little control/ownership | no |

### How spicy, and under whose brand?

| Option | Pro | Con |
|---|---|---|
| **On the app's brand, tasteful‑spicy (recommend)** | authority + acquisition aligned | must stay broadly brand‑safe (App Store, broad users) |
| Separate spicy sub‑brand | freedom to go further | splits effort + audience |
| Purely SFW attention data | safest | loses the differentiated "spicy but just data" hook |

## Recommendation

**Run an opt‑in research program led by explicit, consented surveys (Aella
model), with OkTrends‑style aggregate telemetry as a deferred secondary stream —
keeping the product and research pipelines rigorously separate, NSFW behavioral
data permanently out of scope, and methodological transparency as the brand.
Publish on Substack with the 0005 chart style and the product's non‑judgmental
voice.**

1. **Consent layer (`Research/Consent`):** granular, revisable opt‑in — separate
   toggles for *surveys* and *(later) telemetry* — with plain‑language disclosure,
   **right to withdraw and delete** at any time, and an accurate privacy label.
2. **Surveys first (`Research/Surveys`):** reuse 0004's tap‑based UI for in‑app
   surveys; run web surveys too (broader reach). Use **funnel questions** for
   sensitive topics; always offer skip/decline. Topics: attention habits, how
   people feel about interventions, doomscroll relationships, and — tastefully —
   the "spicy" edges, *knowingly answered*.
3. **Rigor as brand:** publish a standing **methodology + ethics statement**;
   **name and bound selection bias**; **buy a representative panel** (Positly/
   Prolific) to quantify skew, like Aella.
4. **Telemetry deferred (`Research/Contribute`):** if/when built, reuse 0007's
   **k‑anonymity + DP**, aggregate‑only, **NSFW excluded**, explicit consent,
   cohort‑size gating.
5. **Editorial:** strong prose + 0005‑style charts; treat it as a real publication
   (cadence, an owned voice), not a content mill.
6. **Platform:** **Substack** to start (owned list, optional paid research‑supporter
   tier — a second revenue line that complements 0006); revisit owned hosting later.
7. **Wire the flywheel:** every post carries an install hook (0007 App Clip/smart
   link); insights reinforce the product thesis and feed the paywall funnel (0006).

### Consent & data lifecycle

```mermaid
sequenceDiagram
    actor User
    participant App
    participant Store as Research store (de-identified)
    participant Blog

    App->>User: "Contribute to research?" (granular, optional, skippable)
    User->>App: opt in to SURVEYS (telemetry separate, default off)
    App->>User: present survey (funnel questions, skip allowed)
    User->>App: answer knowingly
    App->>Store: store de-identified response (NSFW excluded)
    Note over Store: aggregate-only analysis; representative panel for calibration
    Store->>Blog: charts + story (bias disclosed)
    User->>App: withdraw anytime -> delete my contributions
    App->>Store: purge user's research data
```

### The content flywheel

```mermaid
flowchart LR
    Data["consented survey / aggregate data"] --> Story["rigorous, spicy-but-honest post"]
    Story --> Reach["shares + SEO + press (OkTrends effect)"]
    Reach --> Installs["new users (App Clip hook, 0007)"]
    Installs --> Consent["some opt into research"]
    Consent --> Data
    Installs --> Pro["some convert to Pro (0006)"]
    style Story fill:#d6f5d6,stroke:#2e7d32
```

### Sensitive‑topic funnel question (Aella pattern)

```mermaid
stateDiagram-v2
    [*] --> Ask: "Do you ever open apps for reasons you'd rather not admit?"
    Ask --> Decline: skip (always allowed)
    Ask --> Yes: yes
    Yes --> Detail: "Which, and how often?" (multi-select + scale)
    Detail --> Decline
    Detail --> Done: submit (de-identified)
    Decline --> [*]
    Done --> [*]
```

## Example Code

> Illustrative, not compile‑checked. Conceptual schemas, not product code.

**Granular, revisable research consent (separate from product use):**

```swift
struct ResearchConsent: Codable {
    var surveysOptIn = false        // Aella model — explicit, knowing
    var telemetryOptIn = false      // OkTrends model — deferred, default OFF
    var grantedAt: Date?
    var canWithdraw = true          // GDPR: withdraw + delete anytime
    // NSFW behavioral data is NEVER eligible regardless of these flags.
}
```

**A de‑identified survey response (NSFW behavioral logs never included):**

```swift
struct SurveyResponse: Codable {
    let surveyId: String
    let answers: [String: AnswerValue]   // from a knowingly-taken survey
    let coarseCohort: Cohort             // e.g. age band, region band (k-anon friendly)
    // NO deviceId, NO account, NO raw behavioral events, NO sensitive-target logs
}
```

**The hard gate — research can never read sensitive product data:**

```swift
enum ResearchEligibility {
    // Compile-time-ish guarantee: research only ever sees survey responses
    // and (v2) DP-aggregated non-sensitive counts — never the product store.
    static func eligible(_ source: DataSource) -> Bool {
        switch source {
        case .knowingSurvey:            return true
        case .aggregateNonSensitive:    return true   // k-anon + DP, 0007
        case .productBehavioralLogs:    return false  // includes NSFW (0002) — NEVER
        }
    }
}
```

**A standing methodology footer (reused on every post):**

```markdown
> **About this data.** Responses are self-selected from Attention Mirror users
> and volunteers, who skew [state the known skew]. This is **not** a representative
> sample. Where possible we calibrate against a representative panel (n=…).
> Participation was explicit and opt-in; data is de-identified and aggregate;
> contributors can withdraw and delete at any time. We never use private
> in-app behavioral data, and never anything marked sensitive.
```

## Risks And Open Questions

- **Trust collapse from conflating pipelines.** If users feel their private logs
  are being mined, the product's core promise dies. **Mitigation:** strict pipeline
  separation; surveys are *knowing*; telemetry is opt‑in + DP + NSFW‑excluded; say
  so loudly and accurately.
- **NSFW data leak (catastrophic).** **Mitigation:** NSFW behavioral data is
  permanently ineligible for research at the data layer — belt and suspenders.
- **Selection bias undermining credibility.** App users / volunteers aren't
  representative. **Mitigation:** name it, bound it, triangulate with a bought
  representative panel (Aella's move); never over‑claim.
- **The OkCupid backlash risk.** "Experimenting on users" reads badly.
  **Mitigation:** surveys (consented) over passive experiments; transparent ethics
  statement; no manipulation framed as research.
- **GDPR / consent / withdrawal.** Secondary use, EEA transfer, deletion rights.
  **Mitigation:** explicit lawful basis, granular consent, real delete, accurate
  privacy label; consider counsel before launch.
- **Brand‑safety vs. spicy.** Too spicy can clash with a broad wellbeing app, App
  Store positioning, or advertisers. **Mitigation:** tasteful‑spicy on‑brand, or a
  separate sub‑brand for the edgier work; calibrate.
- **Editorial effort.** Real data journalism is a sustained commitment, not a
  side task. **Mitigation:** budget writing/analysis; start with a modest, honest
  cadence.
- **De‑anonymization of small spicy cohorts.** Rare answers + small n can identify.
  **Mitigation:** k‑anon thresholds, suppress small cells, DP noise.
- **Open question — Substack vs. owned?** Start Substack (speed, list, paid tier);
  revisit owned for control/design.
- **Open question — how spicy, and under whose brand?** Decide the editorial line
  and whether the edgiest content lives on a sub‑brand.
- **Open question — do behavioral telemetry at all?** Surveys may be sufficient;
  only add telemetry if DP can be done correctly and there's a clear content need.

## Implementation Checklist

- [ ] Write the **research ethics + methodology statement** (consent,
      de‑identification, bias disclosure, withdrawal) and a GDPR‑sound privacy
      basis.
- [ ] Build the **granular consent layer** (surveys vs. telemetry, default off,
      withdraw + delete), separate from product use.
- [ ] Build the **in‑app survey runner** (reuse 0004 UI) with **funnel questions**
      and always‑available skip; build a **web survey** path for reach.
- [ ] Enforce the **hard gate**: research code can never read product behavioral
      logs or anything `isSensitive` (0002).
- [ ] Stand up the blog on **Substack** (owned list; optional paid tier); define
      the **0005 chart house style**.
- [ ] Plan **representative‑panel calibration** (Positly/Prolific) for flagship
      posts.
- [ ] Wire **install hooks** (0007) and funnel links (0006) into posts.
- [ ] **(Deferred, v2)** opt‑in telemetry using 0007's **k‑anon + DP**,
      NSFW‑excluded, cohort‑gated.

## Validation Checklist

- [ ] No research artifact ever contains raw behavioral events, device/account
      identifiers, or any sensitive/NSFW (0002) data (audit the research store).
- [ ] Every survey is **explicitly opt‑in**, clearly labeled as research, and
      **skippable**; non‑consenting users contribute nothing.
- [ ] A user can **withdraw and delete** all research contributions, and it
      actually purges them.
- [ ] Each published post includes the **bias/methodology disclosure**; flagship
      posts report a representative‑panel comparison.
- [ ] Small/rare cohorts are **suppressed or DP‑noised** so no individual is
      identifiable.
- [ ] The product (on‑device) pipeline is **unchanged** and still works fully with
      research opt‑out.
- [ ] Privacy label + consent copy accurately reflect what's collected; counsel
      sign‑off obtained for GDPR.
- [ ] Posts carry working install/funnel hooks and use the 0005 chart style.

## References

- OkTrends / OkCupid:
  [CJR — OkCupid & data journalism](https://archives.cjr.org/data_points/okcupid_data_journalism.php) ·
  [US News — OkTrends is NSFW and entertaining](https://www.usnews.com/news/blogs/data-mine/2014/07/29/okcupids-data-blog-is-both-nsfw-and-completely-entertaining) ·
  [WUSTL — digging into big data](https://publichealth.wustl.edu/okcupid-digging-big-data/)
- Aella / *Knowingless*:
  [Kink survey design methodology](https://aella.substack.com/p/my-kink-survey-design-methodology) ·
  [How much did selection bias impact my rates?](https://aella.substack.com/p/how-much-did-selection-bias-impact)
- Selection bias:
  [Self‑selection bias (Wikipedia)](https://en.wikipedia.org/wiki/Self-selection_bias) ·
  [Astral Codex Ten — selection bias is a fact of life](https://www.astralcodexten.com/p/selection-bias-is-a-fact-of-life)
- Consent / GDPR / IRB:
  [UCSF IRB — GDPR in human‑subjects research](https://irb.ucsf.edu/gdpr) ·
  [Tufts — GDPR research FAQ](https://viceprovost.tufts.edu/policies-forms-guides/gdpr-research-faqs) ·
  [UVA — secondary use of existing data](https://hrpp.research.virginia.edu/teams/irb-sbs/researcher-guide-irb-sbs/secondary-use-existing-data) ·
  [Meta‑consent via smartphone app](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC5558710/)
- Internal: [0002 — Sensitive content](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) ·
  [0004 — Check‑ins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) ·
  [0005 — Visual design](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) ·
  [0006 — Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md) ·
  [0007 — Viral distribution](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md)
```

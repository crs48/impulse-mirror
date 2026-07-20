# Weekly Review Writer Stack: OpenRouter, Private Cloud Compute, And The Fallback

## Problem Statement

[0038](0038_%5B_%5D_AI_WEEKLY_REVIEWS.md) surveyed the landscape for AI weekly
reviews and landed on a direction. This exploration hones in on **what we
actually build**, per the user's decision:

1. **The OpenRouter integration** — for A/B testing many models against real
   digests.
2. **The Private Cloud Compute integration** — the best long-term solution: no
   key, no server, no accounts, no token cost.
3. **A fallback for older devices** — PCC needs new OS + Apple Intelligence
   hardware, and the app targets iOS 17.

The question is no longer *which options exist* but *how these three fit
together as one coherent stack*: shared types, selection logic, key storage,
build-system mechanics, and the order to build them in.

## Executive Summary

**One protocol, one digest, four writers, one resolver.** Everything from 0038's
survey collapses into a small dependency diagram:

```mermaid
flowchart TD
  D["WeeklyDigest (0038)<br/>~2 KB, aggregates only"] --> P["ReviewWriter protocol"]
  P --> W1["PCCWriter<br/>iOS 27+, AI hardware<br/>LONG-TERM PRIMARY"]:::good
  P --> W2["OpenRouterWriter (.worker)<br/>our Worker, older devices<br/>THE FALLBACK"]:::good
  P --> W3["OpenRouterWriter (.byok)<br/>developer key, DEBUG lab<br/>BUILD FIRST"]:::lab
  P --> W4["TemplateWriter<br/>deterministic, offline<br/>UNIVERSAL FLOOR"]:::floor
  classDef good fill:#dfd,stroke:#0a0;
  classDef lab fill:#ddf,stroke:#00a;
  classDef floor fill:#ffd,stroke:#aa0;
```

The three headline findings that shape the build:

**1. The BYOK lab and the older-device fallback are the same client.** The
Worker in 0038 deliberately speaks OpenRouter's `chat/completions` shape. So
`OpenRouterWriter` is *one* implementation with *two* endpoint modes: `.byok`
(developer's own key, straight to `openrouter.ai`, DEBUG only) and `.worker`
(our proxy, no key in the app, production). Building the A/B lab **is** building
80% of the fallback. This collapses "three integrations" into two and a half.

**2. PCC is an iOS 27 feature, and iOS 27 is in beta today (July 2026).**
`PrivateCloudComputeLanguageModel` shipped at WWDC26; GA lands ~September 2026.
0038 loosely said "iOS 26+" — the on-device model is iOS 26+, but **the PCC
model is iOS 27+**. Practical consequence: the PCC writer is built now against
the beta SDK behind `#if canImport` + `@available` guards (the deployment
target stays 17 — availability guards handle this cleanly), the managed
entitlement application goes in **immediately** because it is not self-serve,
and the feature ships when iOS 27 does. Meanwhile the OpenRouter lab runs today
on any device.

**3. The fallback question has a two-part answer.** "Older devices" get the
Worker (real AI, any device back to iOS 17, ~100 lines of infrastructure we
accepted in 0038). But the *universal* fallback — offline, PCC quota exhausted,
consent declined mid-flight, Worker down — is the deterministic
`TemplateWriter` over the same digest. The cascade is **PCC → Worker →
Template**, resolved per-generation, and every tier produces the same
`WeeklyReview` struct so the UI cannot tell them apart.

Build order: **lab first** (no consent flow, no infra, answers "which model"),
**PCC second** (beta SDK, entitlement clock started), **Worker last** (only
after the lab proves the output beats the template).

## Current State In The Repository

What 0038 established, plus the seams this document newly depends on:

### The DEBUG developer section already exists

[`SettingsView.swift:96-113`](../../AttentionMirror/Settings/SettingsView.swift)
has an established `#if DEBUG` "Developer" section (Dialogue Playground, tree
printing). **The model lab goes here** — same pattern, zero App Store surface,
no consent flow needed because the key is the developer's own and the data is
the developer's own.

### Cross-platform shims are the established pattern

[`PlatformCompat.swift`](../../AttentionMirror/DesignSystem/PlatformCompat.swift)
centralizes `#if os(iOS)` divergence so shared views stay clean. The Mac target
compiles the whole `AttentionMirror/` directory
([`project.yml:183-188`](../../project.yml)), so every file in the writer stack
is cross-platform by default. `FoundationModels` exists on macOS 26+/27+, so
`#if canImport(FoundationModels)` is the right guard — it degrades gracefully
when either target is built with an older SDK.

### What does not exist yet

- **No `URLSession` anywhere** — `OpenRouterClient` is the repo's first HTTP
  client.
- **No Keychain usage anywhere** —
  [`BiometricLock.swift`](../../AttentionMirror/Core/BiometricLock.swift) is
  `LocalAuthentication` only. The BYOK key is the repo's first Keychain item.
  It must **not** go in `UserDefaults`: keys are credentials, and UserDefaults
  is backed up in plaintext.
- **No `WeeklyDigest`, no `InsightEngine`** — 0038's Stage 1 and 0037 remain
  prerequisites. This document assumes both.
- **Mac entitlements lack `network.client`**
  ([`AttentionMirrorMac.entitlements.template`](../../AttentionMirrorMac/AttentionMirrorMac.entitlements.template))
  — outbound calls from the sandboxed Mac app fail without it.

### Counting rules to consume, never re-derive

`Attempt.isCountedReach` (`Attempt.swift:80`), `Outcome.allOpens`
(`Attempt.swift:100`), `MirrorStats.reaches` (`MirrorStats.swift:20`). Stated
once more because the digest builder is where drift would be invisible.

## External Research

### The FoundationModels API surface, verified against WWDC26 material

The WWDC26 sessions confirm the shape 0038's research reported
([session 319](https://developer.apple.com/videos/play/wwdc2026/319/),
[session 241](https://developer.apple.com/videos/play/wwdc2026/241/),
[session 339](https://developer.apple.com/videos/play/wwdc2026/339/)):

- A **`LanguageModel` protocol**; every model conforms.
- `SystemLanguageModel` (on-device, iOS 26+),
  **`PrivateCloudComputeLanguageModel`** (iOS 27+, 32K context, reasoning
  levels, "no account setup, auth, or API keys"), `CoreAILanguageModel`,
  `MLXLanguageModel`.
- All drive the **same `LanguageModelSession`** with the same
  `respond(to:generating:)` API and `@Generable` guided generation.
- Anthropic and Google are shipping **official Swift packages** conforming to
  the same protocol.

⚠️ *Still unverified until the SDK is in Xcode: exact initializer signatures,
the quota-API names (`quotaUsage.status`, `isApproachingLimit`,
`limitIncreaseSuggestion`), and the entitlement string
`com.apple.developer.private-cloud-compute`. These came from session
transcripts and secondary coverage. The first implementation step is literally
"open the iOS 27 beta SDK and confirm the names."*

The `LanguageModel` protocol has a pleasant side effect for the *long* term:
once Anthropic's and Google's packages ship, **Apple's own abstraction becomes a
second model-A/B mechanism** — swap SPM packages, keep every call site. The lab
still matters (it compares 300+ models, not 3), but the production writer may
eventually not need OpenRouter at all.

### OpenRouter, the parts the lab actually uses

- `POST https://openrouter.ai/api/v1/chat/completions` — OpenAI-compatible;
  optional `HTTP-Referer` / `X-Title` headers attribute the app on their
  dashboards.
- `GET https://openrouter.ai/api/v1/models` — the live catalog, **including
  per-model pricing**, which lets the lab compute real cost per report rather
  than estimating. Filter client-side on
  `supported_parameters` containing `structured_outputs` so the picker only
  offers models that honour the schema.
- `response_format: { type: "json_schema", strict: true }` +
  `provider: { require_parameters: true }` so routing never lands on a
  provider that would drop the schema
  ([structured outputs docs](https://openrouter.ai/docs/guides/features/structured-outputs)).
- Keys are pasted once and stored in the **Keychain**
  (`kSecClassGenericPassword`, `kSecAttrAccessibleWhenUnlocked`, no iCloud
  sync — a credential should not ride a backup to another device).

### Availability mechanics: iOS 17 target, iOS 27 API

The standard, well-trodden pattern — nothing exotic:

- Deployment target stays **17.0**. Building with the iOS 27 SDK, references to
  new symbols compile when wrapped in `@available(iOS 27.0, *)` (weak linking
  handles the rest).
- `#if canImport(FoundationModels, _version:)`-style guards keep the file
  compiling on CI machines with older Xcodes; simpler and sufficient here is
  `#if canImport(FoundationModels)` plus `@available` at the type level.
- The Xcode debug menu **Simulate Apple Foundation Models Availability** covers
  the unavailable states without owning every hardware permutation.

### The device population, honestly

| Tier | Requirement | Who has it |
|---|---|---|
| PCC | iOS 27+ (β now, GA ~Sep 2026) + Apple Intelligence hardware (iPhone 15 Pro+) | A minority at launch, the majority in 2–3 years |
| Worker | iOS 17+, any hardware, network | Effectively everyone |
| Template | iOS 17+, no network | Everyone, always |

The fallback is not an edge case — **at launch it is the main path.** The stack
should be built and worded accordingly: PCC is where the product is *going*,
the Worker is where it *starts*.

## Key Findings

1. **`OpenRouterWriter` is one client, two endpoints.** The lab (`.byok`) and
   the older-device fallback (`.worker`) share request/response code because
   the Worker speaks the OpenRouter wire format. Build once.
2. **PCC means iOS 27, not iOS 26.** Beta now, GA ~September. Start the
   entitlement application immediately; it is a managed entitlement with a
   review queue, and it can block a release date we don't control.
3. **The resolver is per-generation, not per-install.** PCC availability
   changes with Settings toggles, model downloads, quota, and network. Resolve
   the writer each Sunday, not once.
4. **Every writer returns the same `WeeklyReview`.** The `@Generable` struct
   and the Worker's JSON schema describe the identical four sections, and the
   template fills the same struct deterministically. The review UI has exactly
   one rendering path.
5. **The lab needs no consent flow.** Developer's key, developer's data, DEBUG
   build. That is what makes it buildable *this week* while the consent screen,
   copy rewrite, and entitlement wait on their own tracks (0038 Stage 4).
6. **The Keychain, not UserDefaults, holds the BYOK key** — first Keychain code
   in the repo, worth wrapping in a small `KeychainItem` helper since PCC never
   needs it but future integrations might.
7. **The digest is writer-agnostic and must stay that way.** No writer gets to
   demand extra fields; anything a writer needs beyond the digest (PCC
   reasoning level, Worker model id) is that writer's configuration, not the
   payload's.

## Options And Tradeoffs

### What serves older devices?

| Option | Reach | Quality | Cost | Verdict |
|---|---|---|---|---|
| **Worker → OpenRouter** | iOS 17+, all hardware | Full — any model we configure | ~$0.03–0.42/user-yr + one Worker | **Yes — the fallback** |
| Template only (no AI below iOS 27) | Everyone | Deterministic, flat | $0 | The floor, not the fallback: at launch this would mean *almost nobody* gets the AI feature |
| BYOK for users | Power users only | Full | $0 to us | Signup wall; contradicts "no accounts". Keep as a hidden power-user option at most |
| On-device `SystemLanguageModel` | iOS 26+ AI hardware | Weak narrative (3–4K ctx, 3B) | $0 | Skip as a *tier*: nearly everyone it reaches can reach PCC one OS version later. Revisit only if PCC quota pressure appears |

The on-device model is the interesting rejection: it *feels* like the natural
middle tier, but its hardware gate is the same as PCC's while its output is
much weaker — it adds a fourth quality level users can perceive without adding
meaningful reach. Two AI tiers (PCC, Worker) plus a floor is the whole story.

### Where does the lab live?

| Option | Verdict |
|---|---|
| `#if DEBUG` Developer section in Settings | **Yes** — established pattern (`SettingsView.swift:96`), zero release surface |
| TestFlight-visible hidden screen | Later, if external testers should compare models; needs consent copy first |
| Separate Mac-only harness app | Overbuild; the Mac target already compiles the same code |

### Writer selection

```mermaid
stateDiagram-v2
  direction TB
  [*] --> Resolve: review due + consent on
  Resolve --> PCC: iOS 27+ ∧ model.isAvailable ∧ quota ok
  Resolve --> Worker: otherwise, network up
  Resolve --> Template: offline
  PCC --> Review: success
  Worker --> Review: success
  PCC --> Worker: quota / guardrail / error
  Worker --> Template: 5xx / timeout / schema-invalid
  Template --> Review: always succeeds
  Review --> [*]: persisted locally
```

One deliberate asymmetry: **PCC falls back to the Worker, but only within the
same consent.** The consent screen (0038 Stage 4) must name *both* processors —
"Apple" alone would be false the moment the cascade demotes. If we ever want a
"PCC-only, never a third party" privacy stance, that is a *user-facing choice*
("Apple only" toggle), not a silent cascade decision.

## Recommendation

Build in three tracks that can proceed mostly in parallel:

- **Track A (now): digest + protocol + lab.** `WeeklyDigest`, `ReviewWriter`,
  `TemplateWriter`, `OpenRouterClient` (`.byok` mode), the DEBUG lab screen.
  Outcome: real A/B data, measured tokens and cost, a model shortlist — and the
  decision gate from 0038 ("does anything beat the template?").
- **Track B (now, calendar-bound): PCC groundwork.** Apply for the entitlement.
  Install the iOS 27 beta SDK, verify the API names, write `PCCWriter` behind
  guards, test with simulated availability. Ships dark until iOS 27 GA.
- **Track C (after the gate): the Worker.** Deploy the 0038 Worker, add
  `.worker` mode to the existing client (a base-URL and auth-header change),
  wire the resolver, then the consent screen and copy work (0038 Stage 4)
  before any release.

```mermaid
sequenceDiagram
  participant Dev as Developer (DEBUG lab)
  participant L as ModelLabView
  participant C as OpenRouterClient (.byok)
  participant OR as OpenRouter

  Dev->>L: paste key (→ Keychain), tap Run
  L->>L: WeeklyDigest.build(ctx) — real data
  L->>C: GET /models (filter structured_outputs)
  C-->>L: catalog + per-token prices
  par for each selected model
    L->>C: chat/completions (schema, require_parameters)
    C->>OR: POST
    OR-->>C: WeeklyReview JSON + usage
    C-->>L: review + tokens + latency + $ (from catalog prices)
  end
  L-->>Dev: side-by-side cards vs TemplateWriter baseline
```

## Example Code

**The protocol and the shared result type** — the contract every tier meets:

```swift
/// One review, regardless of who wrote it (0039). The @Generable conformance
/// drives PCC guided generation; the same four fields are the Worker's JSON
/// schema and the template's output, so the UI has exactly one rendering path.
struct WeeklyReview: Codable, Equatable {
    var headline: String       // one sentence
    var changed: [String]
    var steady: [String]
    var noticing: String       // the gentle observation
}

/// A thing that can turn a digest into a review (0039). Implementations:
/// PCCWriter, OpenRouterWriter (.byok / .worker), TemplateWriter.
protocol ReviewWriter {
    /// Cheap, side-effect-free, re-checked every generation — PCC availability
    /// moves with Settings, downloads, quota, and network.
    var isAvailable: Bool { get }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview
}
```

**One OpenRouter client, two modes.** The whole reason the lab pre-builds the
fallback:

```swift
/// The repo's first HTTP client (0039). Two endpoints, one wire format: the
/// Worker deliberately speaks OpenRouter's chat/completions shape, so the lab
/// (.byok) and the production fallback (.worker) are the same code path.
struct OpenRouterWriter: ReviewWriter {
    enum Mode {
        /// DEBUG lab: developer's own key, straight to openrouter.ai.
        case byok(key: String, model: String)
        /// Production fallback: our Worker holds the key and picks the model.
        case worker(url: URL)
    }
    let mode: Mode

    var isAvailable: Bool { true }   // network failure surfaces as thrown error → Template

    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if case .byok(let key, _) = mode {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONEncoder().encode(body(for: digest))
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw ReviewError.upstream
        }
        // Schema-invalid JSON throws here → resolver demotes to TemplateWriter.
        return try Self.decodeReview(data, mode: mode)
    }
}
```

**The PCC writer**, guarded so every target compiles with any SDK:

```swift
#if canImport(FoundationModels)
import FoundationModels

/// The long-term primary (0039). No key, no server, no account: auth rides the
/// user's iCloud session. iOS 27+ / macOS 27+ and Apple Intelligence hardware.
/// ⚠️ API names to be confirmed against the iOS 27 SDK — see 0039 checklist.
@available(iOS 27.0, macOS 27.0, *)
struct PCCWriter: ReviewWriter {
    var isAvailable: Bool {
        // Three distinct unavailable reasons (ineligible / disabled /
        // downloading) are surfaced separately in the review UI, not here.
        PrivateCloudComputeLanguageModel().isAvailable
    }

    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        let session = LanguageModelSession(model: PrivateCloudComputeLanguageModel(),
                                           instructions: ReviewPrompt.system)
        // Digest is the user turn, never interpolated into instructions.
        let payload = try ReviewPrompt.userTurn(digest)
        return try await session.respond(to: payload,
                                         generating: WeeklyReview.self).content
    }
}
#endif
```

**The resolver** — the cascade in one place, so no view ever picks a writer:

```swift
/// PCC → Worker → Template (0039). Resolved per-generation; each demotion is
/// silent to the UI but recorded on the stored review so we can see tier mix.
enum ReviewWriterResolver {
    @MainActor
    static func write(_ digest: WeeklyDigest) async -> (WeeklyReview, tier: String) {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            let pcc = PCCWriter()
            if pcc.isAvailable, let r = try? await pcc.write(digest) { return (r, "pcc") }
        }
        #endif
        if let url = ReviewConfig.workerURL,
           let r = try? await OpenRouterWriter(mode: .worker(url: url)).write(digest) {
            return (r, "worker")
        }
        // The floor never throws: a worse essay, an equally true report.
        return ((try? await TemplateWriter().write(digest)) ?? .empty, "template")
    }
}
```

**The Keychain wrapper** — first credential storage in the repo, kept minimal:

```swift
/// Generic-password storage for the lab's BYOK key (0039). Not synced, not
/// backed up to other devices: a pasted credential should stay on this machine.
enum KeychainItem {
    static func set(_ value: String, for key: String) { /* SecItemAdd/Update */ }
    static func get(_ key: String) -> String? { /* SecItemCopyMatching */ nil }
    static func delete(_ key: String) { /* SecItemDelete */ }
}
```

## Risks And Open Questions

- ⚠️ **PCC API names are transcript-sourced.** `PrivateCloudComputeLanguageModel`,
  the quota API, and the entitlement string all need confirmation against the
  actual iOS 27 SDK before `PCCWriter` is more than a sketch. First task of
  Track B.
- **The entitlement is the schedule risk.** Managed, application-required, and
  approval time is unknown. If it slips past iOS 27 GA, the Worker carries all
  devices for a while — which the architecture tolerates by design, but the
  launch messaging ("processed by Apple") would not.
- **iOS 27 beta churn.** Building Track B against a beta means signatures can
  move before GA. Keep `PCCWriter` small and isolated so churn is contained to
  one file.
- **Consent must name both processors.** The silent PCC→Worker demotion is an
  architecture convenience and a consent hazard. The 0038 Stage 4 screen must
  say "Apple or [provider]" — or we add an "Apple only" toggle and accept that
  those users fall to the template when PCC is unavailable.
- **Tier mix is invisible without recording it.** Store the tier on each
  `WeeklyReview` row; otherwise we cannot answer "what fraction of reviews are
  PCC vs Worker" when deciding whether to keep the Worker running long-term.
- **The lab's cost math depends on catalog prices staying in the `/models`
  response.** They are there today; if OpenRouter moves them, fall back to
  token counts × a bundled price table.
- **Anthropic/Google Swift packages could obsolete `.worker` mode** — if their
  `LanguageModel` conformances allow a proxied key config, the whole stack
  could become FoundationModels-native. Watch, don't wait.
- **Open: does the fallback need to exist at GA, or only the lab + PCC?** If
  launch waits for iOS 27 anyway, shipping PCC-first (template below it) and
  adding the Worker only if tier-mix data shows real demand would delete the
  only piece of infrastructure in the plan. Cheaper, but at-launch reach would
  be small. This is the one genuinely open product call.

## Implementation Checklist

**Track A — digest, protocol, lab (now)**
- [ ] `WeeklyReview` struct (Codable; `@Generable` conformance added in Track B)
- [ ] `ReviewWriter` protocol + `TemplateWriter` floor
- [ ] `WeeklyDigest.build(ctx:)` per 0038 (consumes `MirrorStats.reaches`; evidence floor; sensitivity exclusions + tests)
- [ ] `KeychainItem` helper (first Keychain code; no sync, no backup)
- [ ] `OpenRouterWriter` with `.byok` mode; schema request with `require_parameters`
- [ ] `GET /models` catalog fetch, filtered to `structured_outputs`, prices retained
- [ ] `ModelLabView` in the `#if DEBUG` Developer section: key entry, model
      multi-pick, run-all, side-by-side cards with tokens / latency / cost,
      `TemplateWriter` baseline always shown
- [ ] `ReviewPrompt.system` v1; iterate in the lab; forbid claims absent from `findings`
- [ ] Record lab results; produce the model shortlist and the go/no-go vs template

**Track B — PCC groundwork (now; ships at iOS 27 GA)**
- [ ] Apply for `com.apple.developer.private-cloud-compute` (confirm exact name) — **start immediately**
- [ ] Confirm App Store Small Business Program enrollment
- [ ] Install iOS 27 beta SDK; verify `PrivateCloudComputeLanguageModel`, session, and quota API names
- [ ] Add `@Generable` conformance to `WeeklyReview`
- [ ] `PCCWriter` behind `#if canImport` + `@available(iOS 27, macOS 27, *)`
- [ ] Distinguish the three unavailability reasons in review UI copy
- [ ] Quota states (approaching / reached) routed to the same fallback path
- [ ] Test via Xcode's Simulate Apple Foundation Models Availability
- [ ] Prewarm the session before generation to hide cold start

**Track C — fallback + wiring (after the Track A gate)**
- [ ] Deploy the 0038 Worker (spend ceiling, rate limit, no logging; model + prompt as config)
- [ ] Add `.worker` mode to `OpenRouterWriter` (base URL + auth header only)
- [ ] `ReviewWriterResolver` cascade; store the tier on each saved review
- [ ] `WeeklyReview` SwiftData model + weekly notification + reconciliation (0038 Stage 3)
- [ ] Add `com.apple.security.network.client` to the Mac entitlements template
- [ ] Consent screen naming **both** processors (or "Apple only" toggle) — 0038 Stage 4 gates any release

## Validation Checklist

- [ ] All targets build with the current-release SDK (PCC code compiled out cleanly)
- [ ] All targets build with the iOS 27 beta SDK, deployment target still 17.0
- [ ] Lab: same digest → N models → N schema-valid `WeeklyReview`s side by side
- [ ] Lab: cost figures match OpenRouter's dashboard within rounding for a live run
- [ ] Lab: a model without `structured_outputs` support is absent from the picker
- [ ] BYOK key survives relaunch, is absent from any backup, never appears in logs or UserDefaults
- [ ] `.byok` and `.worker` modes produce byte-identical request bodies (auth header aside)
- [ ] Resolver on iOS 17 device: never references PCC symbols, lands on Worker
- [ ] Resolver with simulated PCC-unavailable: demotes to Worker; offline: to Template
- [ ] PCC quota-reached routes to fallback, and the stored review records the tier
- [ ] Same digest through all three tiers renders in the identical UI with no branching
- [ ] Template output is never an error state: airplane mode Sunday → a readable review
- [ ] Tier recorded on every stored review; a debug view shows the mix
- [ ] Consent screen copy names every processor the cascade can actually reach

## References

- [0038 — AI Weekly Reviews](0038_%5B_%5D_AI_WEEKLY_REVIEWS.md) — the survey this narrows; digest design, Worker sketch, consent/compliance gates
- [0037 — Insights From The Data We Already Have](0037_%5B_%5D_INSIGHTS_FROM_THE_DATA_WE_ALREADY_HAVE.md) — the `InsightEngine` prerequisite
- [WWDC26 session 319 — Build with the new Apple Foundation Model on Private Cloud Compute](https://developer.apple.com/videos/play/wwdc2026/319/)
- [WWDC26 session 241 — What's new in the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2026/241/)
- [WWDC26 session 339 — Bring an LLM provider to the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2026/339/)
- [Foundation Models, Year Two (ivanmagda.dev)](https://ivanmagda.dev/posts/wwdc26-foundation-models-year-two/)
- [OpenRouter — structured outputs](https://openrouter.ai/docs/guides/features/structured-outputs) · [models API](https://openrouter.ai/docs/api-reference/list-available-models) · [OAuth PKCE](https://openrouter.ai/docs/use-cases/oauth-pkce)
- [Apple — TN3193, managing the on-device context window](https://developer.apple.com/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window)

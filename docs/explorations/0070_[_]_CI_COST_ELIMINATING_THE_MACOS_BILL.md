# CI Cost: Eliminating The macOS Bill

## Problem Statement

CI is costing real money every month. The hypothesis in the prompt — "we might
be running on Mac, and Mac might cost a lot more on GitHub Actions" — is
correct, and quantifiably so: **99.2% of the billable load is macOS runner
minutes**, billed at a 10× multiplier against the included pool and ~$0.062/min
beyond it. The question is how to significantly reduce that cost, or eliminate
it altogether.

This document is the *cost* companion to
[0068](0068_[x]_CI_LATENCY_WHERE_THE_MINUTES_GO.md), which attacked
*per-run duration* and already cut ~29–55% out of each run. 0068's levers are
exhausted short of the deferred DerivedData cache; what remains are three
orthogonal axes 0068 deliberately did not touch:

1. **Run count** — how often the expensive workflows fire.
2. **Price per minute** — who supplies the Mac.
3. **Whether a hosted Mac is needed at all.**

## Executive Summary

Everything below is measured, not estimated: 150 workflow runs over 12 days
(2026-07-30 → 2026-08-11), job durations summed from the GitHub API per
runner OS. (The `runs/{id}/timing` endpoint now returns zeros — GitHub's new
billing platform deprecated it — so these are wall-clock job durations, which
is what GitHub bills.)

| Where the minutes went (12 days) | raw min | share of macOS |
|---|---:|---:|
| Weekly Review E2E · `e2e` | 470.7 | 37.5% |
| App CI · `test` | 460.7 | 36.7% |
| Weekly Review E2E · `paid-loop` | 269.1 | 21.5% |
| App CI · `build-mac` | 48.7 | 3.9% |
| Weekly Review Canary | 4.8 | 0.4% |
| **macOS total** | **1,254.1** | |
| all Ubuntu jobs combined | 100.5 | — |

Projected to a month: **~3,135 raw macOS minutes ≈ 31,350 multiplied minutes**
against an included pool of 2,000–3,000. At GitHub's current macOS rate
($0.062/min since the January 2026 price cut), that is roughly
**$180–195/month**, essentially all of it macOS.

Two facts frame every option:

- **This is a private solo repo with heavy agent-driven push cadence**: 77 App
  CI runs and 47 E2E runs in 12 days. Run count is a first-class lever.
- **The dev machine is an Apple-Silicon Mac that already builds this repo
  faster than the hosted runner does** — 0068 measured the full Swift compile
  at ~156s of task time on the local M1 Pro vs ~8m36s on GitHub's 3-core
  runner, and the E2E harness scripts are *documented as local developer
  commands*.

**Recommended path: two phases, ending at $0/month.**

- **Phase 1 (one YAML edit, saves ~45%):** stop running the Weekly Review E2E
  workflow on every PR push. It fires on merge to `main`, on demand, and on a
  PR only when a `run-e2e` label asks for it. ~$190 → ~$105/month.
- **Phase 2 (an afternoon, saves the rest):** register the dev Mac as a
  self-hosted runner and point the four macOS jobs at it. Keep one weekly
  GitHub-hosted clean-machine run so "does it compile on a clean machine with
  the SDKs in" — the stated reason App CI exists — stays verified. The
  remaining hosted minutes (weekly clean run + canary + all Ubuntu jobs) fit
  inside the free included pool. **Bill: $0**, enforced by a $0 Actions
  spending limit.

Alternatives (Xcode Cloud's free 25 h/month, WarpBuild-class third-party
runners) are viable partial substitutes and are analyzed below, but neither
reaches $0 and both add a second platform to maintain.

## Current State In The Repository

### The five workflows and what they cost

| Workflow | Runner | 12-day runs | 12-day macOS min | Monthly cost share |
|---|---|---:|---:|---:|
| [`app-ci.yml`](../../.github/workflows/app-ci.yml) | macOS + 2× Ubuntu | 77 | 509.5 | ~41% |
| [`weekly-review-e2e.yml`](../../.github/workflows/weekly-review-e2e.yml) | 2× macOS | 47 | 739.8 | ~59% |
| [`review-canary.yml`](../../.github/workflows/review-canary.yml) | macOS | 2 (weekly cron) | 4.8 | ~0.4% |
| [`server-ci.yml`](../../.github/workflows/server-ci.yml) | Ubuntu | 19 | 0 | ~0 |
| [`deploy-site.yml`](../../.github/workflows/deploy-site.yml) | Ubuntu | 5 | 0 | ~0 |

```mermaid
pie showData title macOS runner minutes, 12 days (raw)
    "E2E · e2e" : 470.7
    "App CI · test" : 460.7
    "E2E · paid-loop" : 269.1
    "App CI · build-mac" : 48.7
    "Canary" : 4.8
```

The Ubuntu jobs (`bench`, `bench-conformance`, `check`, site deploy) total
100.5 minutes over the same window — at a 1× multiplier they are a rounding
error and **nothing in this document touches them**.

### What 0068 already fixed, and what it left

0068 cut `test` from 12m17s to ~5m30s warm, the E2E pair from 24m to ~16m,
killed a 2.34 GB artifact upload per green run, and fixed the SPM cache. Its
one deferred lever is the DerivedData cache (`irgaly/xcode-cache`), expected
to save maybe 2–3 minutes per job at the price of a false-green risk. Even
fully landed, it cannot change the structure of the bill: **every push to a PR
still spins one to three hosted macOS runners.**

### Why both expensive workflows double-fire

Both `app-ci.yml` and `weekly-review-e2e.yml` trigger on `push: main` **and**
`pull_request`. A merged PR therefore builds the same tree twice — once as the
final PR run, once as the merge commit on `main`. The `main` run is not
useless (it is the SPM cache's single writer and the source-of-truth check on
the default branch), but it is a doubling that a solo repo with
squash-merge-of-green-PRs pays for structurally.

The bigger structural cost is that **E2E fires on every push to a PR that
touches `AttentionMirror/Review/**`, `server/**`, or the harness scripts** —
and with agent-driven development pushing many commits per PR, that was 47
runs in 12 days at ~15.7 macOS-minutes each (cancel-in-progress already
counted; these are actual durations including cancelled runs).

### The load-bearing constraints (what must survive any change)

- **App CI's reason to exist** (its own header): a clean runner is "the source
  of truth for 'does it compile with the SDKs in'" — some dev machines cannot
  fetch Sentry's binary xcframeworks. Any move off hosted runners must keep
  *some* periodic clean-machine build.
- **The E2E harness is the only place the app↔desk contract is exercised**
  (`weekly-review-e2e.yml` header). Reducing its *cadence* is acceptable;
  losing it is not.
- **The canary must run when no dev machine is guaranteed awake** — it is a
  weekly cron with a dead-man's switch. It stays on hosted runners forever;
  at 4.8 min/12 days it is free.
- **The harness scripts already run locally by design.**
  [`scripts/verify-weekly-review.sh`](../../scripts/verify-weekly-review.sh)
  and [`scripts/verify-paid-loop.sh`](../../scripts/verify-paid-loop.sh) are
  documented developer commands; [`scripts/lib/harness.sh`](../../scripts/lib/harness.sh)
  uses PID-suffixed log/derived dirs precisely so concurrent local runs never
  collide. A self-hosted runner is not a new environment for this code — it is
  the environment it was written in.

## External Research

**GitHub pricing, post-January-2026.** GitHub cut per-minute rates effective
2026-01-01: macOS went from $0.080 to **$0.062/min** (Linux to $0.006).
The 10× macOS multiplier against included minutes is unchanged, and private
repos on the Free plan include 2,000 multiplied minutes/month (Pro: 3,000).
Separately, GitHub announced a $0.002/min platform fee on **self-hosted**
runners for March 2026 and then **postponed it indefinitely after community
backlash** — as of mid-2026 self-hosted minutes cost nothing.

**Self-hosted Mac runners are the established cost escape.** The pattern is
well documented: a Mac mini as a GitHub Actions runner via launchd, with
writeups reporting ~90% cost cuts and 2–3× faster builds than hosted Intel-era
runners. A used/new M-series mini (~$600–700) amortizes in about three months
at this repo's spend. The security caveat that dominates self-hosted guidance
— untrusted fork PRs executing code on your machine — **does not apply here**:
private repo, no forks, every branch is authored by the owner (or an agent the
owner already runs on the same machine with more privileges than the runner
would have).

**Xcode Cloud includes 25 compute-hours/month free** with every Apple
Developer Program membership (which this project already pays for, since it
ships a paid app) — that is 1,500 min/month on Apple's own Macs, with paid
tiers at $50/mo for 100 h. Caveats for this repo: the project is
XcodeGen-generated (needs a `ci_post_clone` script to run `xcodegen`), and the
E2E harness needs Postgres + Node + a fake OpenRouter server, which is far
outside Xcode Cloud's happy path. It could absorb App CI's `test`/`build-mac`,
not the E2E pair.

**Third-party runner market, 2026.** BuildJet and Cirrus CI shut down in the
first half of 2026 — a vendor-risk data point in itself. Of the survivors:
WarpBuild offers M4-class macOS runners at **$0.08/min** (more per minute than
GitHub's new rate, but ~2× faster hardware → net ~35% cheaper per build);
Cirrus Runners sells unlimited-minute concurrent slots at $150/month (more
than the entire current bill); Bitrise/Namespace/Depot target teams. None
reaches $0, all add a vendor.

## Key Findings

1. **The bill is macOS, confirmed.** 1,254 of 1,354 measured runner minutes
   (92.6% raw, 99.2% multiplied/billed) are macOS. Optimizing anything Linux
   is pointless.

2. **Run count now dominates per-run cost.** 0068 halved the per-run price;
   the cadence (77 + 47 expensive runs in 12 days) is where the money goes
   now. E2E alone is 59% of macOS minutes because it fires on every PR push.

3. **A same-work-less-money hosted option does not really exist.** GitHub
   already cut prices; WarpBuild-class runners save ~35% net; Cirrus-style
   flat slots cost more than the current bill. Hosted macOS has a price floor
   around $100/month at this cadence.

4. **The $0 option is genuinely available and low-risk here.** Solo private
   repo (no fork-PR attack surface), an Apple-Silicon dev Mac that already
   builds this project ~3× faster than the hosted runner, harness scripts
   designed to run locally, and no self-hosted platform fee. The only real
   losses are the clean-machine guarantee (recoverable with a weekly hosted
   run that fits in the free pool) and CI availability when the machine is
   asleep or away (recoverable with `workflow_dispatch` fallback or,
   eventually, a ~$600 Mac mini).

5. **"Eliminate CI altogether" is the wrong target.** The repo's own history
   says why: App CI exists because three real bugs shipped past local builds
   (0051), the Mac build catches Mac-only breakage (0034, 0066), and the E2E
   harness is the only check on the app↔desk contract (0056). Eliminating the
   *bill* is achievable without eliminating the *checks* — that is the whole
   recommendation.

## Options And Tradeoffs

### A. Gate the E2E workflow off PR pushes

E2E keeps `push: main`, gains `workflow_dispatch`, and runs on PRs only when a
`run-e2e` label is present. A contract-breaking PR then goes red on `main`
right after merge instead of before — acceptable solo, where merge and
fix-forward are the same person, and the label exists for the PRs (server
changes, Review changes) where pre-merge signal is genuinely wanted.

- **Saves:** E2E runs drop from ~47/12d to ~15/12d (the `main` pushes plus
  labeled PRs): ~740 → ~240 macOS min, i.e. **~$75/month**. One YAML edit.
- **Costs:** contract breakage detected post-merge unless labeled.
- **Risk:** low. `main` still runs everything; nothing is deleted.

### B. Self-hosted runner on the dev Mac (→ $0)

Register the M1 Pro (or later a dedicated mini) as a repo-level self-hosted
runner; switch `test`, `build-mac`, `e2e`, `paid-loop` to
`runs-on: [self-hosted, macOS, ARM64]`. Add a **weekly scheduled clean-machine
job on `macos-latest`** that does the full cold `gen.sh` + build-for-testing,
preserving App CI's stated purpose. Set the Actions spending limit to $0.

- **Saves:** the entire remaining bill. Hosted usage falls to the weekly clean
  run (~10 min), the canary (~2.5 min), and Ubuntu jobs — ~600 multiplied
  min/month, inside the free 2,000.
- **Gains beyond money:** the runner is a 10-core M1 Pro with a warm Homebrew,
  warm SPM, and (optionally) persistent DerivedData — expect `test` in
  ~2–3 min cold and far less warm, vs 5m30s hosted. The DerivedData-cache
  question 0068 deferred largely dissolves: incremental state just *persists*
  between runs on a self-hosted machine.
- **Costs:** an afternoon of setup (runner install, launchd keep-alive,
  `caffeinate`), plus ongoing hygiene: the machine must be awake to run CI,
  Xcode versions are now self-managed, and simulator state is shared with the
  human using the machine. Mitigations in the checklist below.
- **Risk:** moderate but well-understood. (1) *Availability* — a closed
  laptop means queued CI; fine solo, and a ~$600 mini ends it permanently at
  three months' payback. (2) *Clean-machine drift* — covered by the weekly
  hosted run. (3) *Security* — the canonical self-hosted danger is untrusted
  fork PRs; this repo has none, and the same machine already runs the same
  code with more privilege at dev time. Run the runner as a separate
  non-admin user anyway.

### C. Xcode Cloud for App CI (free 25 h/month)

Move `test` + `build-mac` to Xcode Cloud; E2E stays on GitHub (with option A).

- **Saves:** ~$70/month of App CI minutes for $0, on Apple's Macs, with the
  membership already paid for.
- **Costs:** a `ci_post_clone` script to install XcodeGen and generate the
  project; a second CI surface (App Store Connect) with its own logs, secrets,
  and status reporting back to GitHub; the E2E pair cannot follow (Postgres +
  Node + fake OpenRouter).
- **Risk:** low-moderate. The 25 free hours (~1,500 min) comfortably cover App
  CI's ~1,150 min/month *at current hosted speed*, but a cadence spike blows
  through the cap mid-month and builds just stop until it resets or a $50/mo
  tier is bought.

### D. Third-party macOS runners (WarpBuild-class)

Drop-in `runs-on:` swap; M4-class hardware at $0.08/min, ~2× faster.

- **Saves:** ~35% net (~$120–130/month instead of ~$190) with zero workflow
  restructuring.
- **Costs:** a vendor with billing and credentials in the build path.
- **Risk:** vendor longevity — BuildJet and Cirrus CI both died in H1 2026.
  A fine choice for a team that must stay hosted; strictly dominated by B for
  a solo repo with a capable Mac.

### E. Eliminate CI; run the scripts locally (pre-push hook)

The harness scripts already run locally; a pre-push hook could run
`verify-weekly-review.sh` and the test suite before every push.

- **Saves:** everything.
- **Costs:** loses green checks on PRs, loses the clean-machine build
  entirely, loses the canary's cron (it must run when the laptop may be shut),
  serializes 10+ minutes of verification into every push — which the
  agent-driven cadence (6+ pushes/day) would either pay in wall-clock or start
  skipping, and a check that gets skipped silently is worse than a bill.
- **Risk:** high — this re-creates the pre-0051 world whose failure (three
  real bugs caught only by a hand-run build) is why App CI exists. **Option B
  delivers the same $0 while keeping every check; E is strictly worse.**

### F. Make the repository public (free hosted minutes)

Public repos pay nothing on standard runners. Listed for completeness: this is
the source of a paid App Store product with a research corpus and a licensing
surface (0069); open-sourcing it is a product decision far bigger than a CI
bill, and hosted macOS on public repos is also the slowest runner class.
**Not pursued.**

### Comparison

| | Monthly bill | Keeps all checks | Keeps clean-machine truth | New surface to maintain | Effort |
|---|---:|:---:|:---:|---|---|
| Today (post-0068) | ~$190 | ✅ | ✅ | — | — |
| A · gate E2E | ~$105 | ✅ (post-merge) | ✅ | none | 1 YAML edit |
| A + B · self-hosted | **$0** | ✅ | ✅ weekly | launchd runner on the Mac | an afternoon |
| A + C · Xcode Cloud hybrid | ~$35 | ✅ | ✅ | App Store Connect CI | a day |
| A + D · WarpBuild | ~$70–80 | ✅ | ✅ | third-party vendor | trivial |
| E · no CI | $0 | ❌ | ❌ | discipline | — |

```mermaid
flowchart TD
    Q1{"Willing to run a
    runner on your Mac?"} -- yes --> B["A + B · self-hosted
    $0/month
    ★ recommended"]
    Q1 -- no --> Q2{"OK managing a second
    CI in App Store Connect?"}
    Q2 -- yes --> C["A + C · Xcode Cloud hybrid
    ~$35/month"]
    Q2 -- no --> D["A + D · third-party runners
    ~$70–80/month"]
    A0["A alone · gate E2E
    ~$105/month
    do this today regardless"] --> Q1
    style B fill:#dfd,stroke:#0a0
    style A0 fill:#ffd,stroke:#cc0
```

## Recommendation

**Do A today. Do B this week. End state: $0/month, all checks intact, faster
feedback than today.**

Concretely:

1. **Phase 1 — gate E2E off unlabeled PR pushes.** One edit to
   `weekly-review-e2e.yml`. Instantly removes ~45% of the bill and is
   independently correct: an every-push cadence for a 16-macOS-minute
   contract check was never proportionate once PRs became many-push.

2. **Phase 2 — self-hosted runner + weekly hosted clean run + $0 spending
   limit.** The four macOS jobs move to the dev Mac; a new weekly
   `clean-build` scheduled job keeps the packaged-SDK compile verified on a
   pristine hosted image; the canary stays hosted and cron'd; the spending
   limit makes the $0 a guarantee rather than a hope. If the
   laptop's availability becomes annoying, buy a used M-series mini
   (~$600, pays back in ~3 months) — that is an operational upgrade later,
   not a prerequisite.

Target architecture:

```mermaid
flowchart LR
    subgraph gh["GitHub-hosted (free pool, ~600 mult. min/mo)"]
        BENCH["bench + bench-conformance<br/>ubuntu · every PR"]
        SRV["server-ci / deploy-site<br/>ubuntu"]
        CLEAN["clean-build<br/>macos-latest · weekly cron<br/>the 'SDKs on a clean machine' truth"]
        CAN["review-canary<br/>macos-latest · weekly cron<br/>needs no dev machine awake"]
    end
    subgraph sh["Self-hosted Mac (M1 Pro, $0)"]
        T["test · every PR/main"]
        BM["build-mac · every PR/main"]
        E["e2e · main + label"]
        P["paid-loop · main + label"]
    end
    PR["PR push"] --> BENCH & T & BM
    MAIN["merge to main"] --> E & P
    LBL["'run-e2e' label"] --> E & P
    style sh fill:#dfd,stroke:#0a0
    style CLEAN fill:#ddf,stroke:#00c
```

## Example Code

### Phase 1 — `weekly-review-e2e.yml` trigger gate

```yaml
on:
  push:
    branches: [main]
    paths: [ ... unchanged ... ]
  pull_request:
    # types must include labeled/unlabeled so applying the label (re)triggers
    types: [opened, synchronize, reopened, labeled]
    paths: [ ... unchanged ... ]
  workflow_dispatch:

jobs:
  e2e:
    # On PRs, only when asked. A push to main always runs; the label is the
    # opt-in for pre-merge signal on contract-touching PRs.
    if: >
      github.event_name != 'pull_request' ||
      contains(github.event.pull_request.labels.*.name, 'run-e2e')
    ...
  paid-loop:
    if: >
      github.event_name != 'pull_request' ||
      contains(github.event.pull_request.labels.*.name, 'run-e2e')
    ...
```

### Phase 2 — pointing a job at the self-hosted Mac

```yaml
  test:
    runs-on: [self-hosted, macOS, ARM64]
    timeout-minutes: 45
    steps:
      - uses: actions/checkout@v4
      # Xcode is whatever the machine has: the weekly clean-build job on
      # macos-latest is now the pin against toolchain drift, not this job.
      # brew/xcodegen/xcbeautify are already present; `brew install` is an
      # idempotent no-op kept so the job still passes on a fresh machine.
      - name: Install XcodeGen and xcbeautify
        run: brew install xcodegen xcbeautify
      - name: Generate the project
        run: ./scripts/gen.sh
      - name: Test (iOS)
        run: |
          set -o pipefail
          xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
            -destination "id=$( ... same picker ... )" \
            CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO test | xcbeautify
```

(The SPM cache steps come out of the self-hosted jobs entirely — the packages
persist on disk between runs, which is the whole point.)

### Phase 2 — the weekly clean-machine job (new, in `app-ci.yml`)

```yaml
  # The clean-runner truth App CI's header promises, now weekly instead of
  # per-push: a pristine hosted image, cold gen.sh, cold packages, the
  # packaged SDKs fetched from the network. Catches what a warm self-hosted
  # machine structurally cannot: a build that only works because of state.
  clean-build:
    if: github.event_name == 'schedule' || github.event_name == 'workflow_dispatch'
    runs-on: macos-latest
    timeout-minutes: 45
    steps: [ ... exactly today's hosted test job, SPM cache and all ... ]
```

with `schedule: - cron: "0 4 * * 1"` added to `app-ci.yml`'s `on:` block.

### Phase 2 — runner installation on the Mac (one-time)

```bash
# As a dedicated non-admin user, e.g. `ciworker`:
mkdir ~/actions-runner && cd ~/actions-runner
# (download + config per the repo's Settings → Actions → Runners → New self-hosted runner)
./config.sh --url https://github.com/crs48/attention-mirror --token <one-time-token> \
  --labels macOS,ARM64 --unattended
# Keep it alive across reboots as a LaunchAgent, and keep the machine awake
# while it works:
./svc.sh install && ./svc.sh start
sudo pmset -c sleep 0 displaysleep 10   # on AC power: never sleep, screen may
```

## Risks And Open Questions

- **Machine availability is now CI availability.** A closed lid queues every
  macOS job. Acceptable solo (the person merging is the person whose lid is
  closed); the standing mitigations are `workflow_dispatch` on everything, the
  weekly hosted clean run as a backstop, and eventually a dedicated mini.
- **Toolchain drift.** Hosted `macos-latest` tracks new Xcode images
  automatically; the self-hosted Mac updates when Chris updates it. The weekly
  clean-build run is the tripwire: it uses the newest hosted Xcode, so an
  API-availability break surfaces within a week rather than at submission.
- **Simulator contention.** The harness boots its own simulator and the
  runner shares the machine with a human who also uses simulators.
  PID-suffixed dirs already prevent file collisions; if device-level collisions
  show up in practice, dedicate a named simulator to CI
  (`xcrun simctl create ci-iphone ...`) and have the picker prefer it.
- **Secrets on the dev machine.** `review-canary` stays hosted, so pilot
  tokens never land on the self-hosted runner. The E2E jobs use only fakes.
  Keep it that way: nothing self-hosted should need a production secret.
- **The free-pool math assumes cadence holds.** Weekly clean run (~10 min
  macOS = 100 multiplied) + canary (~25) + Ubuntu (~250) ≈ 600 of 2,000
  included minutes. Even a 3× spike stays free — but the $0 spending limit
  turns an overrun into a visibly failed hosted job rather than a charge,
  which is the correct failure mode.
- **Does the E2E label gate leak minutes on `main` reds?** A contract break
  merged unlabeled goes red on `main` and costs one E2E cycle to see —
  self-hosted after Phase 2, so the cost is wall-clock only.
- **Xcode Cloud remains the best hosted fallback.** If self-hosting is ever
  retired (machine sold, policies change), option C at ~$35/month is the
  fallback of record, and its main precondition (a `ci_post_clone` that runs
  XcodeGen) is worth keeping in mind when touching `scripts/gen.sh`.

## Implementation Checklist

### Phase 1 — cadence (do first, measurable alone)
- [x] Add `labeled` to `pull_request.types` and `workflow_dispatch` to
      `weekly-review-e2e.yml`
- [x] Add the `run-e2e` label gate (`if:`) to both `e2e` and `paid-loop`
- [x] Create the `run-e2e` label in the repo
- [x] Note in the workflow header that PR runs are opt-in and why (this doc)

### Phase 2 — self-hosted
- [x] Create a non-admin `ciworker` account on the Mac; install the runner
      under it with labels `macOS, ARM64`; `./svc.sh install` as a LaunchAgent
      — **installed under the existing user instead** (`~/actions-runner`,
      LaunchAgent `actions.runner.crs48-attention-mirror.*`): creating an
      account needs admin rights the implementing agent did not have. The
      threat model tolerates this (solo private repo, no fork PRs, the same
      user already runs the same code at dev time with more privilege), but
      migrating to a `ciworker` account remains worthwhile hygiene:
      `./svc.sh uninstall`, remove the runner in repo Settings, re-register
      under the new account. Labels are the registration defaults
      (`self-hosted, macOS, ARM64`), which is what the jobs target.
- [x] `pmset` so the machine does not sleep on AC power — already the
      machine's standing configuration (`pmset -g custom`: AC `sleep 0`);
      nothing to change. On battery it still sleeps, which is the availability
      caveat the Risks section already owns.
- [x] Switch `test`, `build-mac` (app-ci.yml) and `e2e`, `paid-loop`
      (weekly-review-e2e.yml) to `runs-on: [self-hosted, macOS, ARM64]`
- [x] Remove the SPM cache/restore steps and the `Select the newest Xcode`
      step from the self-hosted jobs (disk persistence and the machine's Xcode
      replace them); leave `brew install` lines as idempotent no-ops
- [x] Add the weekly `clean-build` job to `app-ci.yml` (hosted, cron +
      `workflow_dispatch`), reusing today's full hosted `test` steps —
      **landed as its own `clean-build.yml` instead**: a `schedule` or
      `workflow_dispatch` trigger on `app-ci.yml` would fire every job in the
      file, forcing `if: github.event_name != 'schedule'` guards onto all
      four. A separate workflow is the same intent without the guards, and it
      also covers the clean **Mac** build, which the in-file sketch did not.
- [x] Keep `review-canary.yml` on `macos-latest` — verify nothing else
      references hosted macOS outside `clean-build` and the canary
- [ ] Set the Actions spending limit to $0 in account billing settings
- [x] Update `CLAUDE.md`'s build-coverage caveat: CI now runs on a warm
      self-hosted machine; the weekly `clean-build` is the clean-machine truth

### Addendum (requested at implementation time)
- [x] Committed pre-commit hook that runs the tests for the areas a commit
      touches (`.githooks/pre-commit`, wired by `scripts/gen.sh` via
      `core.hooksPath`), so every commit is tested locally before it exists —
      husky-style behavior, but as a plain committed hook because the repo
      deliberately has no root `package.json` for husky to hang off.
      `AM_SKIP_HOOK=1` is the escape hatch; CI stays the real gate.

### Deliberately not doing
- [x] ~~Eliminate CI / pre-push hooks only~~ — re-creates the pre-0051 world
- [x] ~~Make the repo public for free minutes~~ — a product decision, not a CI one
- [x] ~~Cirrus-style flat-fee slots~~ — $150/mo exceeds the entire current bill
- [x] ~~DerivedData cache (0068 option F)~~ — dissolved by self-hosting;
      close it out in 0068 when Phase 2 lands

## Validation Checklist

- [x] A PR push touching `AttentionMirror/Review/**` without the `run-e2e`
      label runs **no** E2E jobs (they show as skipped); adding the label
      triggers them — both halves observed on PR #100 (which touches the E2E
      workflow file, a filtered path): run `31547207332` completed with both
      jobs `skipped`; applying the label spawned run `31547447036`, which ran
      both jobs and succeeded
- [x] A merge to `main` still runs both E2E jobs — the merge of PR #100
      itself: push run `31547838387`, both jobs on the self-hosted runner,
      conclusion `success`, no label involved
- [x] `test`/`build-mac`/`e2e`/`paid-loop` execute on the self-hosted runner
      — all four ran on the enrolled dev-Mac runner on PR #100. One caveat
      worth recording: the job-level check-runs lagged GitHub's run-level
      conclusions by several minutes (runs concluded `success` while their
      jobs still displayed `queued`), so trust `gh run view --json
      status,conclusion` over the checks list right after a self-hosted run
- [x] Self-hosted `test` completes in ≤3 min warm (vs 5m30s hosted) —
      **1m45s on its first run** (23:37:57 → 23:39:42, worker log), with the
      runner's workspace not even warm yet; `build-mac` behind it took 29s on
      the DerivedData `test` had just heated. The E2E pair: 2m51s + 1m31s,
      vs 10m08s + 6m23s hosted
- [ ] The weekly `clean-build` run goes green on `macos-latest` with a cold
      SPM resolve — the packaged-SDK compile is still verified on a clean
      image. **Blocked at implementation time**: the account's Actions budget
      is already exhausted this cycle, so every hosted job fails at start
      with "an Actions budget is preventing further use" (observed on PR
      #100's Ubuntu bench jobs, 2–3s failures with zero steps). Dispatch
      `clean-build.yml` once the budget resets or is raised
- [ ] The canary's Monday cron still fires and pings the dead-man's switch —
      same budget block applies until the cycle resets; the workflow itself
      is untouched by this change
- [ ] A full month's hosted usage (billing page) stays inside the included
      pool: **$0 charged**, with the spending limit at $0
- [x] All 360+ tests still run per App CI invocation; `MigrationTests`,
      `WebContractTests`, `WebTrackingTests` still appear in the log —
      `Executed 376 tests, with 6 tests skipped and 0 failures` in 8.9s
      (job `93962152807`; the suite that took 38s on the hosted runner), all
      three named suites present
- [ ] `gh run list` a week after Phase 2 shows hosted macOS jobs only for
      `clean-build` and `review-canary`

## References

### In this repository
- [`docs/explorations/0068_[x]_CI_LATENCY_WHERE_THE_MINUTES_GO.md`](0068_[x]_CI_LATENCY_WHERE_THE_MINUTES_GO.md) — the per-run cost work this builds on
- [`.github/workflows/app-ci.yml`](../../.github/workflows/app-ci.yml), [`weekly-review-e2e.yml`](../../.github/workflows/weekly-review-e2e.yml), [`review-canary.yml`](../../.github/workflows/review-canary.yml)
- [`scripts/lib/harness.sh`](../../scripts/lib/harness.sh), [`scripts/verify-weekly-review.sh`](../../scripts/verify-weekly-review.sh), [`scripts/verify-paid-loop.sh`](../../scripts/verify-paid-loop.sh) — the locally-runnable harness
- [`docs/explorations/0056_[_]_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md`](0056_[_]_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md) — why the E2E harness and canary exist

### Measurements (this document)
- 150 runs, 2026-07-30 → 2026-08-11, job durations summed per runner label
  from `gh api repos/crs48/attention-mirror/actions/runs/{id}/jobs`
  (the `timing` endpoint now returns zeroed `billable` blocks)

### Salvaged from a superseded parallel exploration

A parallel exploration written 2026-08-10 ("The CI Bill, And Whether To Leave
GitHub", on the never-merged `claude/0069-ci-cost` branch, deleted after this
doc landed) measured the same bill from the full run history — 181 runs,
June–August 2026, billing each job the way GitHub does (`max(1,
ceil(seconds/60))` per job, macOS drawing at 10× against included minutes).
Its month-by-month table is worth keeping because this doc's 12-day window
cannot show it:

| Month | macOS jobs | macOS min | Linux min | included-minute units (10× macOS) |
|---|---:|---:|---:|---:|
| 2026-06 | 4 | 4 | 10 | 50 |
| 2026-07 | 59 | 471 | 88 | 4,798 |
| 2026-08 (first 10 days) | 86 | 767 | 120 | 7,790 |

The durable datum is the shape: July ran at roughly $17/month and August at
~5× that rate, so the bill tracked development volume, not pricing — which is
why Phase 2's $0 end state beats any per-minute optimization. That doc also
priced Depot explicitly, and declined it: macOS at $0.08/min against GitHub's
post-January $0.062, gated behind a $200/month Startup-plan floor (Depot's
"half the price of GitHub" launch claim predates the January 2026 rate cut
and is now inverted).

### External
- [Update to GitHub Actions pricing — GitHub Changelog](https://github.blog/changelog/2025-12-16-coming-soon-simpler-pricing-and-a-better-experience-for-github-actions/) — the January 2026 rate cut
- [Pricing changes for GitHub Actions](https://github.com/resources/insights/2026-pricing-changes-for-github-actions) — macOS $0.062/min; self-hosted platform fee postponed
- [GitHub Actions free tier limits — CICDCalculator](https://cicdcalculator.com/github-actions-free-tier) — 2,000 included minutes, 10× macOS multiplier
- [25 hours of Xcode Cloud now included with the Apple Developer Program — Apple](https://developer.apple.com/news/?id=ik9z4ll6)
- [Xcode Cloud subscriptions — Apple](https://developer.apple.com/news/?id=5hlzzu3u) — $50/mo per 100 h beyond the free 25 h
- [Self-hosting macOS GitHub Runners — Joseph Duffy](https://josephduffy.co.uk/posts/self-hosting-macos-github-runners)
- [Saving $4000+/month with self-hosted runners — featherless software design](https://jeffverkoeyen.com/blog/2025/10/17/SelfHostingMacMinis/)
- [iOS CI/CD cost 2026: macOS runners, build times, real bills — CICDCalculator](https://cicdcalculator.com/ci-cd-cost-for-ios-apps)
- [The best GitHub Actions runners in 2026 — Bitrise](https://bitrise.io/blog/post/best-github-actions-runners-in-2026-and-hidden-pricing-traps-to-avoid) — BuildJet and Cirrus CI shutdowns
- [Fast macOS runners for GitHub Actions — WarpBuild](https://www.warpbuild.com/blog/macos-runners) and [WarpBuild pricing](https://www.warpbuild.com/pricing) — macOS M4 at $0.08/min
- [awesome-github-actions-runners](https://github.com/neysofu/awesome-github-actions-runners) — the third-party runner landscape

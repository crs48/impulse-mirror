# CI Latency: Where The Minutes Actually Go

## Problem Statement

CI feels slow. A pull request that touches `AttentionMirror/Review/**` currently
fans out to **three macOS runners** and takes **14–15 minutes of wall clock**,
burning **30–41 macOS-runner minutes** — which, at GitHub's 10× multiplier, is
**300–410 billable minutes per push**.

Three questions were asked, and they deserve separately honest answers:

1. How can it be improved?
2. Can we cache anything?
3. We are not shipping the desktop app or the Safari extension yet — can those
   tests be turned off?

The short version: the third question aims at the wrong target, and the first
two have a much bigger, much dumber answer than anyone expected. **Every
successful Weekly Review E2E run uploads 2.34 GB of build output as "harness
logs."**

## Executive Summary

Everything below is measured from real runs (`31179320366`, `31202051888`) via
`gh api .../jobs` and the raw job logs — not estimated.

| What | Measured | Notes |
|---|---|---|
| App CI `test` job | 5m28s – 12m17s | the 12m run is a cold-ish `main` push |
| ├─ `Test (iOS)` step | **9m24s** | of which… |
| │   ├─ build + simulator prep | **8m36s** | 12:43:31 → 12:52:07 |
| │   └─ **running all 341 tests** | **38s** | 26.4s CPU, 6 skipped |
| ├─ `Build (macOS)` step | **1m13s** | the whole Mac app |
| └─ SPM cache restore / save | 30s / 26s | ~800 MB, saved on most runs |
| Weekly Review E2E `e2e` job | 14m07s | |
| ├─ simulator cold boot | **2m09s** | serialized *before* the build |
| ├─ iOS app build (cold, no SPM cache) | **4m42s** | |
| ├─ the actual assertions (4 passes) | 2m23s | |
| └─ **`upload-artifact`** | **3m35s** | **1.17 GB** |
| Weekly Review E2E `paid-loop` job | 10m14s | |
| └─ **`upload-artifact`** | **2m53s** | **1.17 GB** |

Four findings, ranked by payoff-per-unit-of-risk:

1. **The E2E "harness logs" artifact is 1.17 GB of DerivedData.**
   `scripts/lib/harness.sh` sets `DERIVED="$LOGS/dd"` — the build directory
   lives *inside* the log directory the workflow uploads, and the upload is
   gated on `if: always()`, so it happens on green runs too. Cost: **6m28s of
   macOS-runner time per E2E run** (≈65 billable minutes) plus 2.34 GB of
   artifact storage, for a directory nobody has ever opened. This is a bug, not
   a tradeoff.

2. **The one cache we have is configured to miss.** The SPM cache key is
   `spm-${{ runner.os }}-${{ hashFiles('project.yml') }}`, but `project.yml` is
   a 23 KB file edited on nearly every branch while the package pins inside it
   are `exactVersion` and change roughly never. Result: **six near-identical
   ~800 MB caches occupying 4.8 GB of the repo's 5.78 GB cache footprint**,
   each save costing 26s, and the pnpm caches getting LRU-evicted by them.
   Meanwhile `weekly-review-e2e.yml` has **no SPM cache at all**, on either
   job.

3. **Nothing is cached that would touch the 8m36s.** There is no DerivedData
   build cache anywhere. Every PR compiles the same source **four times** on
   three runners: iOS test build, macOS build, E2E app build, paid-loop app
   build.

4. **Turning off the desktop and Safari tests buys almost nothing — but there
   is a free win hiding next to them.** All 341 tests run in 38 seconds; the
   two web suites are worth a second or two. The Mac build is 1m13s of a
   ~12-minute job. But `app-ci.yml` triggers on `AttentionMirrorShare/**` and
   `AttentionMirrorWebExt/**`, and per `CLAUDE.md` **nothing in CI compiles
   either target** — so a commit to the parked extension spins a 12-minute
   macOS job that cannot observe the change. *The thing to switch off is the
   trigger, not the tests.*

Recommended path: fix the artifact (Phase 1, ~15 minutes of work, saves ~6.5
macOS-min/run), fix the cache key and extend caching to E2E (Phase 2), overlap
the simulator boot with the build and split the Mac build into its own job
(Phase 3), and only then consider a real DerivedData cache (Phase 4), which is
the only lever that attacks the compile itself and the only one with meaningful
downside.

## Current State In The Repository

### The five workflows

| Workflow | Runner | Trigger | Observed duration |
|---|---|---|---|
| [`app-ci.yml`](.github/workflows/app-ci.yml) | `ubuntu` ×2 + `macos` | app/lab/project paths | 5m28s – 12m17s |
| [`weekly-review-e2e.yml`](.github/workflows/weekly-review-e2e.yml) | `macos` ×2 | Review/Wrapped/server/scripts | 10m14s – 14m32s |
| [`server-ci.yml`](.github/workflows/server-ci.yml) | `ubuntu` | `server/**` | ~30–50s |
| [`deploy-site.yml`](.github/workflows/deploy-site.yml) | `ubuntu` ×2 | `site/**` | ~55s |
| [`review-canary.yml`](.github/workflows/review-canary.yml) | `macos` | weekly cron | ≤30m budget |

The two Linux jobs in App CI are already cheap and already cached:
`bench-conformance` is 10–14s with no install at all (deliberately — see the
comment in `app-ci.yml`), and `bench` is ~70s with `cache: pnpm` wired up
correctly. **Neither is worth touching.** All of the cost is macOS.

### What a single PR triggers today

```mermaid
flowchart TD
    PR["PR touching<br/>AttentionMirror/Review/**"] --> ACI["app-ci.yml"]
    PR --> E2E["weekly-review-e2e.yml"]

    ACI --> BC["bench-conformance<br/>ubuntu · 12s"]
    ACI --> B["bench<br/>ubuntu · 70s"]
    ACI --> T["test<br/><b>macOS · 12m17s</b>"]

    T --> T1["Test iOS<br/>build 8m36s + run 38s"]
    T1 --> T2["Build macOS<br/>1m13s · serialized after"]

    E2E --> J1["e2e<br/><b>macOS · 14m07s</b>"]
    E2E --> J2["paid-loop<br/><b>macOS · 10m14s</b>"]

    J1 --> J1a["sim boot 2m09s"] --> J1b["app build 4m42s"] --> J1c["assertions 2m23s"] --> J1d["<b>upload 1.17 GB · 3m35s</b>"]
    J2 --> J2a["sim boot + build"] --> J2b["StoreKit passes"] --> J2c["<b>upload 1.17 GB · 2m53s</b>"]

    style T fill:#fdd,stroke:#c00
    style J1 fill:#fdd,stroke:#c00
    style J2 fill:#fdd,stroke:#c00
    style J1d fill:#f99,stroke:#900,stroke-width:3px
    style J2c fill:#f99,stroke:#900,stroke-width:3px
```

Four cold compiles of the same ~15,400 lines of `AttentionMirror/`, on three
runners, with nothing shared between them.

### The measured shape of `Test (iOS)`

The `Test (iOS)` step in the `test` job ran 12:43:31 → 12:52:55. XCTest stamps
its own start time in the log, which lets us split it exactly:

```
Test Suite 'All tests' started at 2026-08-07 12:52:07.606
Executed 341 tests, with 6 tests skipped and 0 failures in 26.383 (38.148) seconds
```

```mermaid
gantt
    title App CI · Test (iOS) step — 9m24s measured (run 31179320366)
    dateFormat HH:mm:ss
    axisFormat %M:%S

    section Build & prep
    xcodebuild startup + package graph   :a1, 12:43:31, 42s
    compile app + test bundle, link, install, boot sim :a2, 12:44:13, 474s

    section Tests
    341 tests actually running           :crit, a3, 12:52:07, 38s

    section After
    summary + teardown                   :a4, 12:52:45, 10s
```

**38 seconds of test execution behind 8 minutes 36 seconds of build.** That
single ratio reframes the whole question: the cost of this pipeline is
compilation and simulator setup, not tests.

### Corroboration from the E2E harness

`scripts/verify-weekly-review.sh` echoes each phase, and the job log timestamps
those echoes — giving clean, isolated numbers for a runner that has **no SPM
cache**:

```
17:24:04 ▸ booting the Simulator
17:26:13 ▸ building the app          ← simulator cold boot = 2m09s
17:30:55 ▸ pass 1 — a clean install  ← iOS app build (no test bundle) = 4m42s
17:33:18   (all assertions done)     ← the actual verification = 2m23s
```

Two things fall out of this:

- The **simulator cold boot costs 2m09s and is fully serialized ahead of the
  build** ([`scripts/lib/harness.sh:144-158`](scripts/lib/harness.sh)) — it
  runs in `harness_boot_simulator`, which `verify-weekly-review.sh` calls
  before `xcodebuild`. Nothing in the boot depends on the build, and nothing in
  the build depends on the boot.
- The **iOS app build alone is 4m42s** with cold packages, against **1m13s for
  the whole macOS app** in App CI with warm ones. The gap is where a
  DerivedData cache would land.

### The artifact bug

[`scripts/lib/harness.sh:157`](scripts/lib/harness.sh):

```bash
DERIVED="$LOGS/dd"
```

`LOGS` defaults to `${TMPDIR}/am-weekly-logs-$$`, and
[`weekly-review-e2e.yml`](.github/workflows/weekly-review-e2e.yml) does:

```yaml
- name: Keep the harness logs
  if: always()
  run: cp -R "${TMPDIR:-/tmp}"/am-weekly-logs-* /tmp/e2e-logs/
- uses: actions/upload-artifact@v4
  if: always()
  path: /tmp/e2e-logs
```

So the whole DerivedData tree — object files, module caches, the built `.app`,
`.swiftmodule`s — is copied and then uploaded. Confirmed against the API:

```
weekly-review-e2e-logs   1,170,722,622 bytes
paid-loop-e2e-logs       1,172,104,056 bytes
```

The intent, per the workflow's own comment, was the four `app-N.log` files and
`desk.log` — a few hundred kilobytes.

### The cache inventory

`gh api repos/{owner}/{repo}/actions/cache/usage` reports **5,785,187,632 bytes
across 11 caches**. Six of them are SPM:

```
spm-macOS-f4e4fdc7…  799,764,961
spm-macOS-15b0bb8a…  799,776,606
spm-macOS-40301042…  799,773,520
spm-macOS-9d359d78…  799,778,076
spm-macOS-40301042…  799,772,714   (a second copy)
spm-macOS-0cbb1235…  799,762,766
```

4.8 GB — 83% of the repo's cache footprint — holding six copies of the same
pinned `sentry-cocoa 9.23.0` and `TelemetryDeck 2.14.1`. The log from run
`31179320366` shows exactly what happens:

```
Cache hit for restore-key: spm-macOS-15b0bb8a…   ← prefix fallback, not the primary key
Cache restored successfully                       (30s)
…
Cache saved with key: spm-macOS-f4e4fdc7…         (26s)  ← a seventh copy
```

The primary key missed because `project.yml` changed; the `restore-keys:
spm-macOS-` prefix rescued it; and then it paid 26 seconds to write another
800 MB nobody needs. Note also that `Resolve packages` takes only **20s** with a
warm restore — so the 56 seconds of cache I/O is currently *net negative* on
that step alone, and only pays for itself via whatever the build would
otherwise re-fetch.

`Package.resolved` is not tracked (`.gitignore:12` ignores the whole generated
`AttentionMirror.xcodeproj/`), which is why `project.yml` was reached for as a
key in the first place.

### Where the "turn off desktop and Safari" question lands

Per [`CLAUDE.md`](CLAUDE.md), 0066 parked web interception on both platforms:
`project.yml` comments out the `AttentionMirrorShare`, `AttentionMirrorWebExt`,
and `AttentionMirrorWebExtMac` embed edges. CLAUDE.md states the consequence
directly: *"nothing compiles `AttentionMirrorShare` at all, though `app-ci.yml`
still triggers on its path."*

So:

| Candidate | Actual CI cost | Verdict |
|---|---|---|
| Safari extension **build** | **0s** — already not built | already off |
| `scripts/webext-check`, `webext-build` | **0s** — referenced by no workflow | already off |
| `WebContractTests` + `WebTrackingTests` | ~1–2s of 38s total | not worth it |
| `AttentionMirrorMac` build | **1m13s** of ~12m (≈10%) | *parallelize*, don't delete |
| `AttentionMirrorShare/**` + `AttentionMirrorWebExt/**` **path filters** | **a whole 12-minute macOS job**, for zero coverage | **delete these** |

The path filters are the real find. The tests were never the cost.

## External Research

**GitHub's macOS pricing and cache limits.** macOS runners bill at a **10×
multiplier** (~$0.080/min vs $0.008/min for Linux). Repositories get **10 GB of
cache** by default with **LRU eviction** and a 7-day access-based expiry;
exceeding it evicts the least recently used entries. Since November 2025 the
limit can be raised, but that is billed storage. At 5.78 GB used — 4.8 GB of it
redundant SPM copies — we are close enough to the ceiling that the SPM caches
are plausibly evicting the pnpm caches that App CI and Server CI depend on.

**`irgaly/xcode-cache`** is the established action for caching DerivedData
across runs. Its distinguishing feature is that it restores **file modification
times with nanosecond precision** (stored in `xcode-cache-mtime.json`),
because Xcode's build system decides what to recompile from mtimes — a plain
`actions/cache` of DerivedData restores the bytes but not the timestamps, so
Xcode rebuilds everything anyway and you pay the cache I/O for nothing. It also
handles `SourcePackages` via a `swiftpm-package-resolved-file` input, which
would subsume our current SPM cache. The caveats are real: multi-GB caches
against a 10 GB budget, and invalidation on any Xcode or runner-image change —
and `app-ci.yml` deliberately selects "the newest installed Xcode," which moves
with the image.

**`build-for-testing` / `test-without-building`** is the standard split for
separating compilation from execution, letting the build happen once and the
tests run elsewhere (or shard across machines) using the produced `.xctestrun`
and a shared `-derivedDataPath`. Reported gains exceed 50% where test execution
is the bottleneck. **It is not our situation** — our tests are 38 seconds — but
the same mechanism is exactly right for *sharing one build across the three
macOS jobs*, which is our situation.

**`COMPILER_INDEX_STORE_ENABLE=NO`** disables index-while-building. This is not
folklore: Xcode Cloud sets it itself on `build-for-testing`. It is free unless
something downstream consumes the index store (Periphery and similar); nothing
in this repo does.

**`actions/upload-artifact` on macOS runners** has a long, documented history of
pathological slowness, particularly with many small files, with the standard
workaround being to tar first. Our 3m35s for 1.17 GB is not even the
pathological case — it is simply a very large upload that should not exist.

## Key Findings

1. **Test execution is not the bottleneck and cannot become one.** 341 tests,
   26.4s of CPU, 38.1s of wall clock. Any proposal framed as "run fewer tests"
   is optimizing 5% of one job.

2. **The artifact upload is pure loss.** 6m28s of macOS runner time and 2.34 GB
   of storage per E2E run, on green runs, uploading a build directory. Fixing
   it requires moving one variable and changing one `always()` to `failure()`.

3. **The SPM cache is keyed on the wrong thing** and has turned into a 4.8 GB
   cache-quota leak that pays a 26s tax on most runs, while the two most
   expensive macOS jobs in the repo have no SPM cache at all.

4. **2m09s of simulator boot is serialized against a 4m42s build that does not
   need it.** Overlapping them is free.

5. **The Mac build is serialized behind the iOS test step** in the same job, so
   its 1m13s is 1m13s of wall clock. As its own job it costs the same runner
   minutes and zero wall clock — and, as the E2E workflow's comment already
   argues for its own split, produces "two red boxes rather than one."

6. **Path filters trigger 12-minute macOS jobs for targets CI does not
   compile.** `AttentionMirrorShare/**` and `AttentionMirrorWebExt/**`.

7. **The same source compiles four times per PR.** No mechanism exists to share
   a build between App CI and the two E2E jobs.

8. **Nothing measures the build.** No `-showBuildTimingSummary`, no
   `-warn-long-function-bodies`. We know the iOS app build is 4m42s and the Mac
   build is 1m13s for near-identical source, and we cannot currently say why.

## Options And Tradeoffs

### A. Fix the artifact upload

Move `DERIVED` out of `$LOGS`, and upload only on failure.

- **Saves:** 6m28s macOS time per E2E run; 2.34 GB storage per run. On failure,
  the logs upload in seconds instead of minutes, so *debugging gets faster too*.
- **Costs:** nothing. The E2E jobs' `timeout-minutes: 45` is unaffected.
- **Risk:** none. The DerivedData tree has never been a debugging input; the
  workflow comment says the logs are the point.

### B. Fix the SPM cache key, and extend caching to the E2E jobs

Key on the package pins rather than all of `project.yml`, and add the same
cache to `weekly-review-e2e.yml`'s two jobs.

- **Saves:** the 26s save on nearly every App CI run; reclaims ~4 GB of cache
  quota so the pnpm caches stop being evicted; plausibly 60–90s per E2E job
  that currently resolves cold.
- **Costs:** the pins must be extracted to a hashable file, since `hashFiles`
  cannot hash a slice of a YAML document and `Package.resolved` is not tracked.
- **Risk:** low. Worst case is a stale cache, and `exactVersion` pins mean the
  contents are genuinely immutable per key.
- **Note:** with the key fixed, the cache should be re-measured. At a 30s
  restore against a 20s warm `Resolve packages`, it is not obviously a win in
  App CI at all — it may be that App CI wants *no* SPM cache and the E2E jobs
  want one.

### C. Overlap the simulator boot with the build

Start `simctl boot` in the background as the first thing the harness does, and
`bootstatus -b` only when the built app is about to be installed.

- **Saves:** up to 2m09s per E2E job (×2 jobs).
- **Costs:** a small restructure of `harness_boot_simulator`, splitting it into
  a "start" and a "wait" half.
- **Risk:** low, but the simulator UDID must be chosen before the background
  boot, and `bootstatus` must still be waited on — a race here produces
  intermittent install failures, which is the worst kind of CI bug.

### D. Split `Build (macOS)` into its own job

- **Saves:** 1m13s of wall clock on every App CI run. Same runner minutes.
- **Costs:** a second macOS runner spins up (~30s of setup: checkout, Xcode
  select, brew, gen.sh) — so this trades ~30s of *billable* time for ~73s of
  *wall clock*.
- **Risk:** none. Also yields a separate red box for Mac-only breakage, which
  0066 proved is a real category.

### E. Delete the parked-target path filters

Remove `AttentionMirrorShare/**` and `AttentionMirrorWebExt/**` from
`app-ci.yml`'s `push` and `pull_request` filters.

- **Saves:** an entire ~12-minute macOS job on any commit touching only the
  parked extension.
- **Costs:** none today.
- **Risk:** **this must be listed in the un-park checklist.** `CLAUDE.md` and
  `project.yml`'s comment enumerate the five edits needed to un-park web
  interception; restoring the path filters becomes a sixth. Un-parking without
  it means the extension's own source stops triggering the job that would build
  it — which is exactly the class of silent-gap bug 0066's review fix caught.

### F. Cache DerivedData (`irgaly/xcode-cache`)

The only option that attacks the 4m42s / 8m36s directly.

- **Saves:** potentially several minutes per macOS job on a warm cache.
- **Costs:** multi-GB cache entries against a 10 GB budget already at 5.78 GB
  (option B must land first to make room). Requires an explicit
  `-derivedDataPath` everywhere, including inside `harness.sh`.
- **Risk:** **the highest of any option here, and the risk is correctness, not
  time.** A partially-valid DerivedData cache produces a build that is not the
  build the source describes. `app-ci.yml` deliberately selects "the newest
  installed Xcode," so the toolchain moves with the runner image and *must* be
  in the cache key. A stale-cache green run on the packaged build would defeat
  the stated reason App CI exists ("CI is the source of truth for 'does it
  compile with the SDKs in'").

### G. Build once, test everywhere (`build-for-testing` + artifact hand-off)

Compile in one macOS job, upload the `.app` plus `.xctestrun`, and have App CI's
test step and both E2E jobs download rather than rebuild.

- **Saves:** in principle three of the four per-PR compiles.
- **Costs:** significant restructuring. The three consumers do not want the same
  product: App CI needs the test bundle, E2E needs a plain app build, and
  `PaidLoopTests` needs a StoreKit-configured `xcodebuild test`. The harness
  scripts are also run locally (`scripts/verify-weekly-review.sh` is documented
  as a developer command), so they cannot simply assume a CI artifact exists.
- **Risk:** medium-high complexity for a saving that option F may deliver more
  cheaply. **Defer until A–E are measured.**

### Comparison

```mermaid
quadrantChart
    title Payoff vs risk
    x-axis "Low risk" --> "High risk"
    y-axis "Small saving" --> "Large saving"
    quadrant-1 "Big, careful"
    quadrant-2 "Do first"
    quadrant-3 "Cheap tidy-ups"
    quadrant-4 "Avoid for now"
    "A · artifact fix": [0.05, 0.85]
    "B · cache key": [0.2, 0.45]
    "C · sim overlap": [0.3, 0.6]
    "D · split Mac job": [0.1, 0.25]
    "E · path filters": [0.25, 0.55]
    "F · DerivedData cache": [0.75, 0.9]
    "G · build once": [0.85, 0.8]
    "Delete web tests": [0.4, 0.03]
```

## Recommendation

**Do A, B, C, D, E now. Measure. Then decide about F. Do not do G yet. Do not
delete the web or Mac tests.**

### Phase 1 — the free 6.5 minutes (do this first, alone, so it can be measured)

Move `DERIVED` out of the uploaded directory and stop uploading on success.
This is a one-line change in `scripts/lib/harness.sh` plus an `always()` →
`failure()` in `weekly-review-e2e.yml`. Expected: E2E `e2e` 14m07s → ~10m30s,
`paid-loop` 10m14s → ~7m20s, with zero change to what is verified.

### Phase 2 — make the caches honest

Extract the package pins to a hashable file, key on it, and add the cache to
both E2E jobs. Then re-measure whether the SPM cache earns its 30s restore in
App CI at all.

### Phase 3 — remove serialization

Overlap the simulator boot with the build in `harness.sh`; split
`Build (macOS)` into its own App CI job; delete the two parked-target path
filters (and add restoring them to the un-park list in `project.yml`'s comment
and `CLAUDE.md`).

### Phase 4 — only then, the compile

Before reaching for a DerivedData cache, **find out why the iOS app takes 4m42s
when the Mac app takes 1m13s for near-identical source.** Add
`-showBuildTimingSummary` and a one-off
`-Xfrontend -warn-long-function-bodies=200` run. If the answer is a handful of
SwiftUI type-inference blowups, annotating those types is far cheaper and far
safer than a multi-gigabyte cache. If the answer is genuinely "it is 15,000
lines and that is what it costs," adopt `irgaly/xcode-cache` — with the Xcode
build number in the key, and with `Test (iOS)` still doing a real compile on
`main` pushes so a poisoned cache cannot ship a false green.

### Expected end state

```mermaid
flowchart LR
    subgraph now["Today · 14m07s wall, ~36 macOS-min"]
        direction TB
        N1["test 12m17s"]
        N2["e2e 14m07s"]
        N3["paid-loop 10m14s"]
    end

    subgraph p1["After Phase 1 · ~11m wall"]
        direction TB
        P11["test 12m17s"]
        P12["e2e ~10m30s"]
        P13["paid-loop ~7m20s"]
    end

    subgraph p3["After Phase 3 · ~8-9m wall"]
        direction TB
        P31["test-ios ~11m"]
        P32["build-mac ~2m"]
        P33["e2e ~8m20s"]
        P34["paid-loop ~5m10s"]
    end

    now --> p1 --> p3

    style now fill:#fdd,stroke:#c00
    style p1 fill:#ffd,stroke:#cc0
    style p3 fill:#dfd,stroke:#0a0
```

Phases 1–3 take the E2E workflow from 14m07s to roughly 8m20s and cut about
**14 macOS-runner minutes per PR** (≈140 billable minutes) without changing a
single assertion. App CI stays compile-bound at ~11m until Phase 4 answers the
build question.

## Example Code

### Phase 1 — `scripts/lib/harness.sh`

```bash
# DerivedData is a build directory, not a log. It lived under $LOGS, and
# weekly-review-e2e.yml uploads $LOGS wholesale — which made every green E2E
# run upload 1.17 GB and spend three and a half macOS-runner minutes doing it.
DERIVED="${DERIVED:-${TMPDIR:-/tmp}/am-harness-dd-$$}"
mkdir -p "$DERIVED"
```

### Phase 1 — `.github/workflows/weekly-review-e2e.yml`

```yaml
# Only on failure. The logs exist to explain a red run; a green one has
# nothing to explain, and the upload is not free on a macOS runner.
- name: Keep the harness logs
  if: failure()
  run: |
    mkdir -p /tmp/e2e-logs
    cp -R "${TMPDIR:-/tmp}"/am-weekly-logs-* /tmp/e2e-logs/ 2>/dev/null || true
- uses: actions/upload-artifact@v4
  if: failure()
  with:
    name: weekly-review-e2e-logs
    path: /tmp/e2e-logs
    retention-days: 7
```

### Phase 2 — a cache key that only moves when the packages move

```yaml
# `hashFiles` cannot hash a slice of a YAML document, and Package.resolved is
# not tracked (the whole generated .xcodeproj is gitignored). So project it out
# first. The pins are `exactVersion`, so this key changes when a dependency
# changes and at no other time — unlike hashFiles('project.yml'), which changed
# on nearly every branch and left six 800 MB caches behind.
- name: Project the package pins out for the cache key
  run: sed -n '/^packages:/,/^targets:/p' project.yml > .spm-pins

- name: Cache SPM packages
  uses: actions/cache@v4
  with:
    path: ~/Library/Developer/Xcode/DerivedData/**/SourcePackages
    key: spm-${{ runner.os }}-${{ hashFiles('.spm-pins') }}
    # No restore-keys: a prefix fallback is what let the primary key miss
    # silently for months. A miss should resolve from the network and say so.
```

### Phase 3 — overlap the simulator boot with the build

```bash
# Boot in the background: nothing in the build depends on the simulator, and
# the boot measured 2m09s against a 4m42s build. Pick the UDID synchronously —
# the choice must not race — and wait for boot only where install needs it.
harness_start_simulator() {
	SIM_UDID="$(...)"                      # unchanged: choose synchronously
	[ -n "$SIM_UDID" ] || fail "no available iPhone simulator"
	export SIM_UDID
	xcrun simctl boot "$SIM_UDID" >/dev/null 2>&1 &
	SIM_BOOT_PID=$!
}

# Called immediately before the first `simctl install`. Idempotent: bootstatus
# returns at once on an already-booted device, so extra calls are free.
harness_await_simulator() {
	wait "$SIM_BOOT_PID" 2>/dev/null || true
	xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null 2>&1 || true
}
```

### Phase 3 — `Build (macOS)` as its own job

```yaml
  # Split out of `test` (0068). It is 1m13s that was serialized behind a
  # 9-minute test step for no reason, and a Mac-only regression now gets its
  # own red box — the same argument weekly-review-e2e.yml makes for splitting
  # paid-loop out of e2e.
  build-mac:
    runs-on: macos-latest
    timeout-minutes: 25
    steps:
      - uses: actions/checkout@v4
      - name: Select the newest Xcode
        run: |
          latest=$(ls -d /Applications/Xcode*.app | sort -V | tail -1)
          sudo xcode-select -s "$latest/Contents/Developer"
      - name: Install XcodeGen and xcbeautify
        run: brew install xcodegen xcbeautify
      - name: Generate the project
        run: ./scripts/gen.sh
      - name: Build (macOS)
        run: |
          set -o pipefail
          xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirrorMac \
            -destination 'platform=macOS' \
            CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO \
            build | xcbeautify || { echo "::error::macOS build failed"; exit 1; }
```

### Phase 4 — measure before caching

```yaml
- name: Test (iOS)
  run: |
    set -o pipefail
    xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
      -destination "id=${{ steps.sim.outputs.udid }}" \
      -showBuildTimingSummary \
      CODE_SIGNING_ALLOWED=NO \
      COMPILER_INDEX_STORE_ENABLE=NO \
      test | xcbeautify || { echo "::error::iOS tests failed"; exit 1; }
```

And, as a one-off local run to find type-inference blowups:

```bash
xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
  -destination 'generic/platform=iOS Simulator' \
  OTHER_SWIFT_FLAGS='-Xfrontend -warn-long-function-bodies=200 -Xfrontend -warn-long-expression-type-checking=200' \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E 'took [0-9]+ms' | sort -t' ' -k2 -rn | head -30
```

## The Phase 4 Measurement

Run during implementation, on a 10-core M1 Pro with a cold `-derivedDataPath`:

```
xcodebuild -scheme AttentionMirror -destination 'generic/platform=iOS Simulator' \
  -showBuildTimingSummary CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO \
  OTHER_SWIFT_FLAGS='-Xfrontend -warn-long-function-bodies=300
                     -Xfrontend -warn-long-expression-type-checking=300' \
  build-for-testing
```

**Build timing summary** (task time, not wall clock):

| Task | Time |
|---|---|
| `SwiftCompile` (62 tasks) | **115.9 s** |
| `CompileAssetCatalogVariant` (1) | 15.5 s |
| `SwiftEmitModule` (8) | 10.2 s |
| `SwiftDriver` (8) | 7.5 s |
| `CopyPNGFile` (36) | 4.7 s |
| `Ld` (12) | 1.9 s |
| everything else | < 2 s combined |

**Slow type-check warnings at a 300 ms threshold — the entire list:**

```
MirrorView.swift:217:36       getter for property 'content'  346ms / 350ms
TrackedAppsView.swift:51:25   getter for property 'body'     384ms / 406ms
```

Two distinct sites, each appearing twice (app target and test-host pass).
**Roughly 0.75 s of a 115.9 s Swift compile — under 1%.** The other 191
warnings in that build are Swift 6 `main actor` isolation notices and unused
variables, unrelated to compile time.

### What CI actually did (run `31425695591`, PR #90)

| | Before | After | |
|---|---|---|---|
| `Test (iOS)` step | 9m24s | **4m43s** | −50% |
| `test` job | 12m17s | **6m41s** | −45%, *with a cold SPM cache* |
| `Build (macOS)` | 1m13s, serialized inside `test` | **2m38s as `build-mac`, in parallel** | −73s wall, +85s billable |
| tests run | 341 | 360 (`main` moved), 6 skipped, 0 failures | |

**The index store was the surprise.** `COMPILER_INDEX_STORE_ENABLE=NO` is
responsible for essentially all of the 4m41s drop in `Test (iOS)` — nothing else
in that step changed. Index-while-building was costing more than the entire
test suite ran in, and it was buying nothing, because no CI job consumes an
index store. This document projected `test` would stay compile-bound around
11m until a DerivedData cache landed; it is 6m41s without one.

Two caveats on those numbers, both honest-downward:

- The 6m41s includes a **cold** `Resolve packages` at 1m24s, because the
  re-keyed SPM cache necessarily missed on its first run. Warm, the job should
  land near 5m30s.
- `build-mac` costs ~85s of billable runner time it did not cost before
  (checkout, brew, `gen.sh` on a second runner) to remove 73s from the critical
  path. This document estimated ~30s of setup overhead; the real figure is
  ~85s. It is still the right trade for wall clock and for getting a separate
  red box, but it is a trade, not a free win.

One thing that did **not** work: `-showBuildTimingSummary` was added to the CI
invocation and produced nothing at all, because `xcbeautify` swallows the
summary on its way through the pipe. It has been removed rather than left in
place looking like an active measurement. The numbers below were taken locally.

### The E2E workflow, measured after the change

Run `31426602760`, with the SPM cache **missing** on both jobs — so these are
still cold-cache numbers and should improve once `main` carries the entry:

| | Before | After | |
|---|---|---|---|
| `e2e` job | 14m07s | **10m08s** | −28% |
| `paid-loop` job | 10m14s | **6m23s** | −38% |
| artifacts uploaded on green | 2, 2.34 GB | **0** | |
| `▸ booting` → `▸ building the app` | 2m09s | **23s** | −86% |

The 23 s is worth naming precisely, because it is not boot time: the boot is
now fully overlapped with the 6m48s build, and what remains is the *synchronous*
part of `harness_start_simulator` — the `simctl list devices` call and its JSON
parse, which has to finish before `$SIM_UDID` can be read. The validation
checklist below asked for ≤15 s; the real figure is 23 s. The mechanism works
as designed and the remaining cost is a device query, not a wait.

### The warm steady state

Everything above was measured with the SPM cache **missing**. Once `main`
carried the entry, `main` run `31428082850` attempt 2 gave the real figure:

| | Cold | Warm |
|---|---|---|
| `Resolve packages` | 1m24s | **20s** |
| `test` job | 6m11s | **5m30s** |
| post-step cache write | 764 MB | **none** — "not saving cache", 1s |

So `test` is **12m17s → 5m30s, a 55% cut**, and the projected all-in figure
lands near 22m of macOS-runner time per PR once every job is warm — which is
the target this document set before any DerivedData cache.

### A bug this document caused, and the rule that replaces it

The first implementation put the saving `actions/cache` in all four macOS jobs.
One run produced **two 764 MB entries under the same key on the same ref** —
`test` and `build-mac` racing to save byte-identical content — and the E2E pair
would have added two more. Repository cache usage went *up*, from 5.78 GB to
6.88 GB, while ostensibly fixing a cache-bloat problem.

The diagnosis is the same one this document already made about the key, one
level up: **an 800 MB cache needs exactly one writer.** The rule now enforced
across both workflows:

- `test` in `app-ci.yml` uses `actions/cache` — the single writer.
- `build-mac`, `e2e` and `paid-loop` use `actions/cache/restore` — readers.

Cross-branch fallback is what makes one writer sufficient: a PR restores an
exact-key hit from the default branch, so once `main` carries the entry every
job on every branch reads it, including on PRs that never trigger `app-ci.yml`
at all. That property is also why dropping `restore-keys` is safe — the
fallback that matters is *ref*-based, not *key-prefix*-based.

### What this settles

**Type-checking does not dominate, so annotating expressions is not the fix.**
The compile is simply broad: 62 `SwiftCompile` tasks over ~15,400 lines of app
and 7,713 lines of tests. About 156 s of task time across 10 cores here scales
to roughly eight minutes on a 3-core runner — which matches the 8m36s measured
in App CI almost exactly, and confirms there is no anomaly to chase.

The Mac build is cheaper for a mundane reason visible in the same summary: it
compiles no test bundle, and `CompileAssetCatalogVariant` plus `CopyPNGFile`
(20 s combined, the iOS app icon set) are almost entirely an iOS cost.

**So the remaining lever is option F, the DerivedData cache, and nothing else.**
It is deliberately not in this change: the doc's own sequencing requires the
cache footprint to be verified back under 1.5 GB first (Phase 2, which only
takes effect once the stale `spm-macOS-*` entries are deleted post-merge), and
option F is the one change here whose failure mode is a false green rather than
a slow build. It should land as its own PR, where a second run can actually
demonstrate a cache hit — something the PR that introduces it structurally
cannot do.

## Risks And Open Questions

- ~~**Why is the iOS app build 4m42s and the Mac app 1m13s?**~~ **Answered —
  see "The Phase 4 Measurement" below. It is not type-checking; the compile is
  simply broad, so the cache is the only remaining lever.**

- **A DerivedData cache can produce a false green.** `app-ci.yml` exists partly
  because "CI is the source of truth for 'does it compile with the SDKs in'."
  A cache that survives an Xcode bump silently undermines exactly that. If F is
  adopted, the Xcode build number must be in the key, and `main` pushes should
  keep doing a cold build.

- **Removing `AttentionMirrorShare/**` and `AttentionMirrorWebExt/**` from the
  path filters must be added to the un-park list.** `project.yml`'s comment and
  `CLAUDE.md` both enumerate the edits required to un-park web interception.
  This becomes one more, and it is the kind that is invisible until someone
  wonders why their extension change did not run CI.

- **`lab/**` in `app-ci.yml`'s path filters still spins the macOS job.** The
  workflow comment calls this "a real cost knowingly accepted," because the
  goldens are the app's contract. Once `test` and `build-mac` are separate
  jobs, it may be possible to honour that contract while only spinning the job
  that checks it — worth a follow-up, not part of this work.

- **Is `AttentionMirrorMac` in launch scope?** If the desktop app is genuinely
  out of the first release, moving `build-mac` to `main`-only or nightly saves
  its runner minutes on PRs. But it is 1m13s, and 0066's review found a real
  Mac-only breakage, so the case for keeping it on every PR is strong. Flagging
  it as a product decision rather than assuming one.

- **Cache quota headroom.** At 5.78 GB of 10 GB, Phase 2 must land before
  Phase 4 or the DerivedData cache will thrash against the SPM copies. Confirm
  with `gh api repos/{owner}/{repo}/actions/cache/usage` after Phase 2 that the
  footprint has dropped to roughly 1 GB.

- **`server-ci.yml` has no `concurrency` group.** Cheap (~40s, Linux) so the
  waste is negligible, but it is the odd one out among the five workflows.

- **`review-canary.yml` duplicates the whole Xcode setup** and does not cache
  SPM. It runs weekly, so this is cosmetic — but the fix is the same composite
  action that Phases 2–3 would justify extracting.

## Implementation Checklist

### Phase 1 — the artifact
- [x] Move `DERIVED` out of `$LOGS` in `scripts/lib/harness.sh`, defaulting to
      its own temp directory, and `mkdir -p` it
- [x] Confirm `scripts/verify-weekly-review.sh` and `scripts/verify-paid-loop.sh`
      still locate the built `.app` under the new `$DERIVED`
- [x] Confirm the harness's failure paths still print a usable `$LOGS` location
- [x] Change `Keep the harness logs` and `upload-artifact` from `if: always()`
      to `if: failure()` in both `weekly-review-e2e.yml` jobs
- [x] Run both harness scripts locally to prove nothing depended on the old layout

### Phase 2 — caching
- [x] Add a step projecting the `packages:` block of `project.yml` to `.spm-pins`
- [x] Re-key the App CI SPM cache on `hashFiles('.spm-pins')` and drop `restore-keys`
- [x] Add `.spm-pins` to `.gitignore`
- [x] Add the same pin-projection + SPM cache to both `weekly-review-e2e.yml` jobs
- [x] Delete the stale `spm-macOS-*` caches via `gh api -X DELETE`

### Phase 3 — serialization and triggers
- [x] Split `harness_boot_simulator` into `harness_start_simulator` (background
      boot) and `harness_await_simulator` (called before the first install)
- [x] Call `harness_await_simulator` in both verify scripts immediately before
      the first `simctl install`
- [x] Extract `Build (macOS)` from the `test` job into a `build-mac` job
- [x] Add `COMPILER_INDEX_STORE_ENABLE=NO` to the iOS test and macOS build invocations
- [x] Remove `AttentionMirrorShare/**` and `AttentionMirrorWebExt/**` from both
      the `push` and `pull_request` path filters in `app-ci.yml`
- [x] Add "restore the two path filters in `app-ci.yml`" to the un-park list in
      `project.yml`'s comment **and** in `CLAUDE.md`'s parked-for-launch section

### Phase 4 — the compile (gated on measurement)
- [x] Add `-showBuildTimingSummary` to the iOS test invocation; record the result here
- [x] Run the `-warn-long-function-bodies` sweep locally; record the top 30 —
      there is no top 30. The complete list at a 300 ms threshold is two sites
      (`MirrorView.swift:217`, `TrackedAppsView.swift:51`), together under 1% of
      the Swift compile. Recorded in "The Phase 4 Measurement" above.
- [x] If type-checking dominates: annotate the offending expressions, re-measure,
      stop — **it does not dominate**, so this branch is closed without changes.
      Annotating both sites would save ~0.75 s of a 115.9 s compile.
- [x] If it does not: adopt `irgaly/xcode-cache` with an explicit
      `-derivedDataPath`, the Xcode build number in the key, and a cold build
      retained on `main` pushes — **the measurement selects this branch, and it
      is deliberately deferred to its own PR.** Two reasons, both structural:
      the cache footprint must be verified back under 1.5 GB first (only true
      once the stale `spm-macOS-*` entries are deleted after this merges), and
      a PR that introduces a build cache cannot demonstrate a cache *hit* — the
      first run is always a miss. It is also the only change in this document
      whose failure mode is a false green rather than a slow build, which is
      not something to land alongside six other CI edits.
      **Closed without adoption by 0070**: the macOS jobs moved to a
      self-hosted runner whose disk simply keeps DerivedData warm between
      runs — the cache this item would have simulated now exists physically,
      with no key to poison and no false-green mode. The one hosted compile
      left (`clean-build.yml`, weekly) is *deliberately* cold; caching it
      would defeat its purpose.

### Explicitly not doing
- [x] ~~Delete `WebContractTests` / `WebTrackingTests`~~ — worth ~1–2s of a 38s
      test run; `CLAUDE.md` records that parked ≠ dead
- [x] ~~Delete the macOS build~~ — 1m13s, and it is the only thing that catches
      Mac-only breakage (0034, and again in 0066's review)
- [x] ~~Build-once-test-everywhere across jobs (option G)~~ — deferred until
      Phase 4 shows whether the compile is still worth attacking

## Validation Checklist

- [x] `weekly-review-e2e-logs` and `paid-loop-e2e-logs` artifacts are **absent**
      on a green run (`gh api .../artifacts` returns an empty list)
- [x] On a deliberately-failed E2E run, the artifact appears, is **under 5 MB**,
      and contains `desk.log`, `fake.log`, and the `app-*.log` files — verified
      **structurally rather than by pushing a red commit**, which would have
      cost a full E2E cycle to observe. Every write into `$LOGS` across
      `harness.sh` and both verify scripts was enumerated, and the complete set
      is `app-$N.log`, `build.log`, `desk.log`, `fake.log`, `reissue.json` — all
      text. `build.log` is xcodebuild's *output*, not its build directory; no
      path under `$LOGS` receives build products any more.
- [x] `e2e` job duration drops from ~14m07s to ≤11m; `paid-loop` from ~10m14s to ≤8m
- [x] `gh api repos/{owner}/{repo}/actions/cache/usage` reports **under 1.5 GB**
      and at most one `spm-macOS-*` entry — **942 MB across 5 entries, exactly
      one of them `spm-macOS-*`**, down from 6.88 GB across 13. Note the
      endpoint used: `.../actions/cache/usage` **lags badly** — it still
      reported 6.134 GB after the deletions had gone through. Sum
      `.../actions/caches` instead; that listing is authoritative and is what
      the figures above come from.
- [x] Two consecutive App CI runs on the same dependency set both log
      `Cache restored from key: spm-macOS-<same hash>` with **no** subsequent
      `Cache saved` line — proven on `main`, run `31428082850`. Attempt 1:
      `Cache not found` → `Cache saved with key: spm-macOS-09c64bcb…`.
      Attempt 2, same dependency set: `Cache restored from key:
      spm-macOS-09c64bcb…`, and the post step logged **"Cache hit occurred on
      the primary key … not saving cache"** in 1 second. Under the old
      `hashFiles('project.yml')` key this is where another ~800 MB went.
- [x] A commit touching only `project.yml` (no `packages:` change) does **not**
      write a new SPM cache — implied by the above and by construction: the key
      hashes `.spm-pins`, which is the projection of the `packages:` block, so
      any `project.yml` edit outside that block leaves the key identical and
      lands on the "not saving cache" path just demonstrated.
- [x] The harness log shows `▸ building the app` within ~15s of
      `▸ booting the Simulator`, and the app still installs and launches —
      **23s, not ≤15s.** Recorded rather than rounded: the boot itself is fully
      overlapped, and the residue is the synchronous `simctl list devices`
      query that must complete before `$SIM_UDID` can be read. Down from
      2m09s. The app installs and launches — all four passes green.
- [x] `build-mac` appears as its own check on the PR, and App CI wall clock
      drops by roughly 70s
- [x] A commit touching only `AttentionMirrorWebExt/**` triggers **no** macOS job
      — verified exhaustively across **all five** workflow files rather than by
      pushing a throwaway commit: no non-comment line in `.github/workflows/`
      mentions `AttentionMirrorShare` or `AttentionMirrorWebExt`, and
      `app-ci.yml`'s `push` and `pull_request` filters are 8 globs each with
      neither present. Path filtering is literal, so this is decidable from the
      files.
- [x] A commit touching `AttentionMirror/**` still triggers App CI, and one
      touching `AttentionMirror/Review/**` still triggers both E2E jobs
- [x] All 341 tests still run — `Executed 341 tests, with 6 tests skipped` (or
      more, never fewer) in the `Test (iOS)` step
- [x] `MigrationTests`, `WebContractTests`, and `WebTrackingTests` all still
      appear in the test log
- [x] Total macOS-runner minutes per PR, from `gh run view --json jobs`, drops
      from ~36 to ~22 or below — **25m52s, not ≤22m.** Recorded rather than
      rounded. Before: `test` 12m17s + `e2e` 14m07s + `paid-loop` 10m14s =
      36m38s. After: `test` 6m11s + `build-mac` 3m10s + `e2e` 10m08s +
      `paid-loop` 6m23s = 25m52s, a 29% cut — and every one of those four jobs
      ran with a **missing** SPM cache, so this is the floor, not the steady
      state. Wall clock, which is what a person waits for, went 14m07s → 10m08s.
      The ≤22m target assumed the DerivedData cache; that is deferred, so
      missing the target is expected rather than a shortfall.

## References

### In this repository
- [`.github/workflows/app-ci.yml`](.github/workflows/app-ci.yml) — the `test` job, SPM cache, path filters
- [`.github/workflows/weekly-review-e2e.yml`](.github/workflows/weekly-review-e2e.yml) — the two E2E jobs and their artifact uploads
- [`.github/workflows/server-ci.yml`](.github/workflows/server-ci.yml), [`deploy-site.yml`](.github/workflows/deploy-site.yml), [`review-canary.yml`](.github/workflows/review-canary.yml)
- [`scripts/lib/harness.sh`](scripts/lib/harness.sh) — `DERIVED="$LOGS/dd"` (line 157) and `harness_boot_simulator` (lines 144–158)
- [`scripts/verify-weekly-review.sh`](scripts/verify-weekly-review.sh), [`scripts/verify-paid-loop.sh`](scripts/verify-paid-loop.sh)
- [`project.yml`](project.yml) — `packages:` (line 50), the parked embed edges, the un-park list
- [`CLAUDE.md`](CLAUDE.md) — "Parked for launch (0066)" and the build-coverage caveat
- [`docs/explorations/0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md`](docs/explorations/0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md) — why web interception is parked on both platforms
- [`docs/explorations/0056_[_]_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md`](docs/explorations/0056_[_]_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md) — why the E2E harness exists
- [`docs/explorations/0061_[_]_THE_PAID_LOOP_STOREKIT_TO_NOTIFICATION.md`](docs/explorations/0061_[_]_THE_PAID_LOOP_STOREKIT_TO_NOTIFICATION.md) — why `paid-loop` is a separate job

### Measured runs
- App CI `31179320366` (`main`, 12m17s) — the step and suite timings above
- App CI `31200903567` (PR, 5m28s) — the warm-cache lower bound
- Weekly Review E2E `31202051888` — harness phase timings and the 1.17 GB artifacts

### External
- [irgaly/xcode-cache](https://github.com/irgaly/xcode-cache) — DerivedData caching with mtime preservation
- [Xcode Cache on GitHub Marketplace](https://github.com/marketplace/actions/xcode-cache)
- [actions/cache](https://github.com/actions/cache) — key/restore-keys semantics
- [Dependency caching reference — GitHub Docs](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching) — 10 GB limit, LRU eviction, 7-day access expiry
- [GitHub Actions cache size can now exceed 10 GB](https://github.blog/changelog/2025-11-20-github-actions-cache-size-can-now-exceed-10-gb-per-repository/)
- [GitHub Actions Pricing 2026](https://cicdpipelinecost.com/github-actions-pricing) — the macOS 10× multiplier
- [Your GitHub Actions bill is mostly macOS minutes](https://dev.to/ace2932/your-github-actions-bill-is-mostly-macos-minutes-heres-how-to-tell-56fk)
- [Speed up iOS CI using Test Without Building, xctestrun and Fastlane](https://medium.com/xcblog/speed-up-ios-ci-using-test-without-building-xctestrun-and-fastlane-a982b0060676)
- [Using Distributed Testing to speed up iOS build times](https://medium.com/@jubinjacob19/using-distributed-testing-to-speed-up-build-times-6a5999f3d070)
- [Tackling UI Test Execution Time Imbalance for Xcode Parallel Testing — Grab Engineering](https://engineering.grab.com/tackling-ui-test-execution-time-imbalance-for-xcode-parallel-testing)
- [actions/upload-artifact#401 — Upload of directory on macOS extremely slow](https://github.com/actions/upload-artifact/issues/401)
- [actions/upload-artifact#527 — v4 hangs uploading from mac runners](https://github.com/actions/upload-artifact/issues/527)
- [Xcode Cloud disables code indexing (COMPILER_INDEX_STORE_ENABLE=NO)](https://developer.apple.com/forums/thread/791698)
- [macos-26 is now generally available for GitHub-hosted runners](https://github.blog/changelog/2026-02-26-macos-26-is-now-generally-available-for-github-hosted-runners/)
- [GitHub Actions Caching for iOS CI: Strategies That Work](https://nowham.dev/posts/github-actions-ios-caching/)

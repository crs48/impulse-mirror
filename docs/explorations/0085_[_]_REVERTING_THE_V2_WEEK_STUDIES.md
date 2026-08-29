# Reverting The V2 Week Studies

## Problem Statement

The v2 program (explorations 0078–0083, PRs #116–#121) rebuilt the app
around paid one-week studies: a fresh store lineage, a study-only seam rule,
two consumables replacing the subscription, the pack system, desk study
routes, and a five-step purchase funnel. Chris has decided to revert all of
it and return the app to the last good pre-study state — merge commit
`120a808f2e8a7fd18a7b0f132eb3bb2280da054f` ("Merge pull request #115",
2026-08-26) — while **preserving the planning record**: the exploration
documents and design comps written for the v2 effort. The study *code* is
not wanted in the working tree at all afterward.

This document plans how to do that safely: what exactly reverts, what is
deliberately carried forward, which external surfaces (Railway desk, site,
App Store Connect, dev devices) the revert touches, and how to verify the
result byte-for-byte.

## Executive Summary

**Recommended path: a single tree-replacement commit, not a revert chain.**
On this branch, empty the index, restore the entire tree from `120a808f`,
then re-apply a short preserve list (the v2 explorations and design docs,
plus one applied database migration), and commit once. History is kept —
no force push, no rewritten `main` — and validation is a one-line
`git diff` that must come back empty outside the preserve list.

The diff is unusually clean-edged: **all 80 commits** between `120a808f`
and `HEAD` are v2 study work (284 files, +32,671/−11,783). There is nothing
in the range worth cherry-picking around. Three things need care:

1. **A filename collision**: the Shortcuts doc lived at `0078_[_]_…` in the
   old tree and was renumbered to `0084_[_]_…` by v2. The revert must keep
   the 0084 copy and drop the restored 0078 copy.
2. **An applied desk migration**: `server/drizzle/0007_study_ledger.sql` is
   in the production database's journal. Migrations are append-only — the
   file and its `_journal.json` entry stay even though the code that used
   the table goes.
3. **External surfaces**: Railway auto-deploys the desk from `main` (gated
   on Server CI), so merging the revert un-ships the study routes on its
   own; the site needs a redeploy for the legal pages; App Store Connect
   product state and any TestFlight build numbers need a manual pass.

## Current State In The Repository

### The seam: everything after `120a808f` is v2

```bash
git log --oneline 120a808f..HEAD | wc -l   # 80
git diff --stat 120a808f..HEAD | tail -1   # 284 files changed, 32671 insertions(+), 11783 deletions(-)
```

Every commit in the range is study work — the pack system (Wave 0–2), the
store lineage swap and lifecycle (WP2/WP5), the report renderer (WP3/WP7),
the funnel and two-mode home (WP8/WP9), the subscription deletion (WP10),
the docs/legal/canary rewrites, and PR #121's sample-peek tweak. There are
no unrelated bugfixes hiding in the range; nothing needs rescuing.

### What the revert removes (by area)

- **App** (`ImpulseMirror/`, `ImpulseMirrorTests/`, `ImpulseMirrorMac/`):
  `Model/StudySchemaHistory.swift`, `Model/LegacySchemaHistory.swift`,
  `StudyStore`, `StudyPurchase.swift`, `StudyCreditVault`,
  `StudyReviewFlow`, `StudyReportStore`/`StudyProposalsStore`, the funnel,
  the two-mode home, the study report views, and every study test suite —
  56 added files deleted, 55 modified files restored, 16 v1 files
  (PaywallView, Entitlement, the card deck, the multi-mirror home,
  weekly-review machinery) resurrected.
- **Packs** (`Packs/` — 32 files): schemas, taxonomy, templates, family
  packs, app overlays, golden fixtures. Entirely new in v2; entirely gone.
- **Desk** (`server/`): `src/study.ts`, `src/contracts/study.ts`,
  `prompts/classify-v1.txt`, the study tests; `env.ts`/`index.ts`/`db.ts`
  restored to the entitlement-desk shape (`/v1/key`, `ProvisionedKey`).
  Carve-out: the applied migration (below).
- **Lab** (`lab/`): pack preview page, resolver, validators, fixture
  generator — restored to the pre-pack lab.
- **CI** (`.github/workflows/`): `packs-ci.yml` deleted;
  `review-canary.yml` re-pointed back at `/v1/key`;
  `weekly-review-e2e.yml` restored; `server-ci.yml` loses its Packs path
  filter. `scripts/verify-paid-loop.sh` and friends come back.
- **Docs & site**: `CLAUDE.md` back to the v1 repo law (plus a new
  tombstone note, below), `docs/LAUNCH_READINESS_RUNBOOK.md` back to the
  2026-08-10 subscription runbook, `site/` legal pages back to the
  subscription copy.

### What the revert preserves (the whole list)

| Path | Why |
| --- | --- |
| `docs/explorations/0078…0083` (six v2 docs) | The planning record Chris asked to keep |
| `docs/explorations/0084_[_]_SHORTCUTS_CONNECT_SCREEN.md` | Renumbered from 0078 by v2; keeping it avoids un-renaming |
| `docs/design/onboarding-study/`, `docs/design/weekly-report-study/` | The design comps behind 0081/0082 |
| `docs/explorations/0085_[_]_REVERTING_THE_V2_WEEK_STUDIES.md` | This document |
| `server/drizzle/0007_study_ledger.sql` + `meta/_journal.json` | Applied to the production DB; migrations are append-only |

Everything else in the tree becomes byte-identical to `120a808f`.

```mermaid
gitGraph
    commit id: "…v1 work"
    commit id: "120a808 PR#115 (last good)" tag: "target"
    commit id: "PR#116 Wave 0 packs"
    commit id: "PR#117 Wave 1"
    commit id: "PR#118 Wave 2"
    commit id: "PR#119 Wave 3"
    commit id: "PR#120 Wave 4 / WP10"
    commit id: "PR#121 sample peek" tag: "main today"
    commit id: "revert: tree = 120a808 + docs" type: HIGHLIGHT tag: "one commit"
```

## External Research

Reverting a long merge-heavy range has two textbook shapes:

- **`git revert -m 1` per merge** produces one inverse commit per merge and
  needs conflict resolution across ~10 stacked merges. It also has the
  well-known "faulty merge" property: reverting a merge tells git you never
  want those tree changes, so the reverted commits are effectively
  blacklisted from a future re-merge — bringing v2 back later would require
  reverting the reverts ([git-scm revert docs](https://git-scm.com/docs/git-revert),
  [DataCamp on reverting merges](https://www.datacamp.com/tutorial/git-revert-merge)).
- **Tree replacement** (`git rm -rq . && git checkout <target> -- .`)
  produces a single commit whose tree is exactly the target state, with
  history preserved and no conflict resolution at all — the recommended
  shape when the goal is "make the tree look like commit X again" rather
  than "undo one change" ([Baeldung on undoing merges](https://www.baeldung.com/ops/git-merge-conflicts-undo),
  [GitLab: revert and undo changes](https://docs.gitlab.com/topics/git/undo/)).

Both approaches share one caveat: if v2 is ever wanted back, it comes back
by reverting the revert commit (or cherry-picking the old range under new
SHAs), not by re-merging the old branches — their commits remain ancestors
of `main` either way. `git reset --hard` + force push would avoid even
that, but rewrites shared history and erases the v2 record from `main`'s
first-parent line, which directly conflicts with "preserve the intent."

## Key Findings

1. **The seam is perfectly clean.** `120a808f` is a merge commit on
   `main`'s first-parent line, and all 80 commits above it are v2 study
   work. No cherry-picks, no interleaved fixes to protect. This makes tree
   replacement safe and its validation trivial.
2. **The 0078 filename collision is the one docs trap.** Restoring the old
   tree resurrects `docs/explorations/0078_[_]_SHORTCUTS_CONNECT_SCREEN.md`
   while the preserved current docs contain both its renamed successor
   (`0084_[_]_…`) and v2's own `0078_[x]_STUDY_PACKS_…`. The restored old
   copy must be `git rm`'d or the directory carries a duplicate under two
   numbers.
3. **The desk migration is append-only.** `0007_study_ledger` is recorded
   in `server/drizzle/meta/_journal.json` and (given the desk was deployed
   and canaried) applied to the production database. Keeping the `.sql`
   file and journal entry costs nothing — the table sits inert — while
   deleting them invites a future migration to reuse tag `0007` against a
   database that already ran a different `0007`. Dropping the table is
   optional later cleanup via a proper new migration.
4. **Merging to `main` un-deploys the desk automatically.** Railway's
   "Wait for CI" gates deploys on Server CI (see the header comment in
   [server-ci.yml](.github/workflows/server-ci.yml)); the revert touches
   `server/**`, so a green merge redeploys the entitlement-desk code.
   `STUDY_INFERENCE_KEY` on Railway becomes an ignored env var (the old
   `env.ts` never reads it) — harmless, removable at leisure.
5. **Dev devices that ran v2 boot v1 with an empty store.**
   `LegacyCleanup.purgeLegacyLineage` deleted `default.store` on first v2
   launch. The reverted v1 code opens `default.store` and will find
   nothing: reaches, targets, and journal entries recorded before v2 are
   gone on those devices, and Shortcuts automations pinned to old
   `Target.id` UUIDs will hit the 0076 removed-app shape until re-created.
   Only dev/TestFlight devices are affected (the app has not launched), but
   it should be expected, not discovered.
6. **CLAUDE.md must revert *and* gain a tombstone.** The current repo law
   describes v2 as reality. The old law describes v1 correctly — but says
   nothing about the v2 era, and history is full of study code an agent
   could grep into. A short "v2 was built and reverted (0078–0083, 0085);
   do not resurrect study assumptions from history" section prevents the
   exact class of stale-mental-model bug the file exists to prevent.
7. **The v2 explorations keep their `[x]`, plus a status banner.** They
   *were* implemented — the checkbox records history, and this repo already
   has the banner idiom (0078–0081 were amended with post-0082 banners).
   Each of 0078–0083 gets a one-line banner: *"Status (2026-08-28): built
   in waves 1–4, then reverted to `120a808f` by 0085. The code exists only
   in history."*
8. **App Store Connect needs a manual audit.** WP10 deleted the
   subscription *code* during 0079's zero-subscriber window, but the v1
   paywall being restored needs its subscription product to still exist and
   be approvable in ASC; the two study consumables
   (`…study.first`/`…study.repeat`) go dormant but should be verified to
   have **zero sales** before this ships — a sold consumable with no
   restore surface would strand a buyer. If any v2 build reached
   TestFlight, the next v1 build needs a higher build number.

## Options And Tradeoffs

| Option | Shape | Pros | Cons |
| --- | --- | --- | --- |
| **A. Revert chain** | `git revert -m 1` × ~10 merges | Per-PR inverse commits | Heavy conflicts across stacked merges; ~10 noisy commits; same re-merge blacklist as B |
| **B. Tree replacement (recommended)** | One commit: tree = `120a808f` + preserve list | Zero conflicts; single reviewable commit; one-line validation; history intact | Re-landing v2 later means reverting the revert (acceptable — and shared with A) |
| **C. Force reset `main`** | `git branch -f main 120a808f` + push | "Cleanest" tree | Rewrites shared history; erases the v2 record from `main`; loses the preserved docs entirely; contradicts the stated goal |
| **D. Manual deletion in place** | Hand-delete study code from HEAD | — | Re-does WP10's sweep in reverse by hand; no byte-equality guarantee; strictly worse than B |

Option B is the only one that is simultaneously conflict-free, provable,
and history-preserving.

## Recommendation

Do the revert as **one tree-replacement commit on this branch**
(`claude/revert-week-studies-94c01b`, which already carries this doc), PR
it to `main`, and follow the external-surface checklist after merge.

```mermaid
flowchart TD
    A["git rm -rq .\n(empty the index)"] --> B["git checkout 120a808f -- .\n(restore the whole v1 tree)"]
    B --> C["git checkout HEAD -- docs/explorations docs/design\n(preserve the v2 planning record + 0085)"]
    C --> D["git rm docs/explorations/0078_[_]_SHORTCUTS…\n(the pre-rename duplicate)"]
    D --> E["git checkout HEAD -- server/drizzle/0007_study_ledger.sql server/drizzle/meta/_journal.json\n(append-only migration carve-out)"]
    E --> F["Edit CLAUDE.md: restored v1 law + v2 tombstone note\nBanner 0078–0083"]
    F --> G["xcodegen && build && test\n(v1 suite, both schemes)"]
    G --> H["Commit once; PR to main"]
    H --> I["Merge → Server CI green → Railway redeploys v1 desk"]
    I --> J["Redeploy site; ASC/TestFlight audit; dev-device reset note"]
```

After the merge, the app is exactly the PR #115 app: subscription paywall,
weekly review card deck, multi-mirror home, `default.store` lineage
(SchemaV1–V4), `verify-paid-loop.sh` green in CI, weekly canary probing
`/v1/key`.

## Example Code

The whole revert, run at the worktree root on this branch:

```bash
# 1. Tree replacement
git rm -rq .
git checkout 120a808f -- .

# 2. Preserve the v2 planning record (includes this 0085 doc)
git checkout HEAD -- docs/explorations docs/design

# 3. Drop the pre-rename Shortcuts duplicate (lives on as 0084)
git rm 'docs/explorations/0078_[_]_SHORTCUTS_CONNECT_SCREEN.md'

# 4. Keep the applied desk migration (append-only)
git checkout HEAD -- server/drizzle/0007_study_ledger.sql server/drizzle/meta/_journal.json

# 5. CLAUDE.md tombstone + exploration banners (hand edits), then:
git add -A
git commit -m "revert!: return the tree to 120a808f (pre-study v1), keeping the v2 planning docs"
```

Validation is a single expression — the diff against the target outside the
preserve list must be empty:

```bash
git diff --stat 120a808f HEAD -- \
  ':(exclude)docs/explorations' \
  ':(exclude)docs/design' \
  ':(exclude)server/drizzle' \
  ':(exclude)CLAUDE.md'
# → no output
```

And the study vocabulary must be gone from the live tree:

```bash
grep -rE 'StudyStore|StudyPurchase|StudySchemaV1|seamAdmits|study/provision|study/generate' \
  ImpulseMirror ImpulseMirrorMac ImpulseMirrorTests server lab Packs 2>/dev/null
# → no output (Packs/ should not even exist)
```

## Risks And Open Questions

- **Were any study consumables sold?** Must be **zero** (check ASC sales
  for `…study.first`/`…study.repeat`). A single real sale changes the plan:
  the buyer's credit lives in a Keychain vault the v1 code never reads.
  Expectation is zero (pre-launch), but this is a gate, not an assumption.
- **Does the subscription product still exist in ASC?** WP10 deleted the
  code; if the ASC subscription was also removed or expired, the restored
  v1 paywall has nothing to sell. Verify before any v1 build ships.
- **TestFlight build numbers.** If a v2 build was uploaded, the next v1
  build must carry a higher build number despite being "older" code.
- **Dev-device data is already gone.** The v1 `default.store` was purged by
  v2's `LegacyCleanup` on those devices; v1 restarts empty and Shortcuts
  automations need re-creating. No code can undo this; it just needs
  saying out loud.
- **Desk/DB drift.** The study ledger table remains in the production
  database (inert). If it should be dropped, that is a *new* migration
  (`0008_drop_study_ledger`) authored later — never a journal rewrite.
- **The canary's first post-merge run** may race the Railway redeploy; a
  single transient red is possible and self-heals.
- **Re-landing v2 someday** means reverting the revert commit or
  cherry-picking the range under new SHAs — the old branches cannot simply
  be re-merged. The preserved explorations plus history make either viable.

## Implementation Checklist

- [x] On this branch: run the tree replacement (steps 1–4 above).
- [x] Restore `CLAUDE.md` to the `120a808f` version and append the v2
      tombstone section (v2 built and reverted; pointers to 0078–0083 and
      0085; "do not resurrect study code from history").
- [x] Add the reverted-status banner to 0078, 0079, 0080, 0081, 0082, 0083
      (keep their checkboxes as-is).
- [x] `xcodegen generate`; build `ImpulseMirror` and `ImpulseMirrorMac`;
      run the v1 test suite.
- [x] Run `server` typecheck + tests locally (`pnpm typecheck && pnpm test`).
- [x] Run the two validation expressions (diff-empty and grep-empty).
- [x] Commit once; open the PR to `main` with the validation output in the
      body; merge on green.
- [x] Post-merge: confirm Railway redeployed the desk (Server CI green →
      deploy), and that `/v1/key` answers while `/v1/study/*` 404s.
- [x] Redeploy `site/` so the subscription-era legal pages are live again.
- [ ] ASC audit: subscription product present and sellable; study
      consumables have zero sales (gate); optionally remove them from sale.
- [ ] If v2 reached TestFlight: bump the build number past it.
- [x] Optionally remove `STUDY_INFERENCE_KEY` from Railway variables.
- [ ] Rename this file to `0085_[x]_…` when done
      (`docs(exploration): check off the v2 revert`).

## Validation Checklist

- [x] `git diff 120a808f HEAD` excluding `docs/explorations`, `docs/design`,
      `server/drizzle`, `CLAUDE.md` is **empty**.
- [x] The study grep across `ImpulseMirror*`, `server`, `lab` finds
      nothing; `Packs/` does not exist.
- [x] `docs/explorations/` contains exactly one 0078 (`STUDY_PACKS`, `[x]`)
      and the Shortcuts doc only at 0084.
- [x] Full v1 test suite green on the self-hosted runner;
      `weekly-review-e2e.yml` and `verify-paid-loop.sh` green.
- [ ] `review-canary.yml` (weekly-key form) green on hosted runner after
      the desk redeploy.
      **Finding (2026-08-29, dispatched post-revert):** the canary is red,
      and was red at the revert target too — every scheduled run since
      2026-08-10 failed (last green 2026-08-03), weeks before v2 landed.
      Cause: `PILOT_MODE` is off in Railway (no `PILOT_MODE`/`PILOT_TOKEN`
      variables), so `/v1/pilot` 404s and the pilot-path canary reports
      "no API key" — exactly the state `env.ts` documents for the day a
      purchase flow exists. The revert reproduced this faithfully; making
      the canary green again is a decision (re-enable pilot mode, or
      re-point the canary at the entitlement path), not a revert task.
- [ ] A dev device runs the v1 app: multi-mirror home, weekly review, and
      subscription paywall all reachable; no study surface anywhere.
- [x] `server/drizzle/meta/_journal.json` still lists `0007_study_ledger`;
      desk boots clean against the production DB.

## References

- Target commit: `120a808f2e8a7fd18a7b0f132eb3bb2280da054f` (PR #115,
  2026-08-26) — the last pre-study merge on `main`.
- The v2 planning record (preserved):
  `docs/explorations/0078…0083`, `docs/design/onboarding-study/`,
  `docs/design/weekly-report-study/`.
- Deploy gating: [.github/workflows/server-ci.yml](.github/workflows/server-ci.yml)
  header comment (Railway "Wait for CI").
- [git-scm: git-revert](https://git-scm.com/docs/git-revert) — merge-revert
  semantics and the re-merge blacklist.
- [DataCamp: Git Revert Merge Commit](https://www.datacamp.com/tutorial/git-revert-merge)
- [Baeldung: undoing a merge](https://www.baeldung.com/ops/git-merge-conflicts-undo)
- [GitLab: revert and undo changes](https://docs.gitlab.com/topics/git/undo/)

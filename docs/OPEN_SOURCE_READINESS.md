# Impulse Mirror open-source publication record

**Published on 2026-12-13:** [PR #148](https://github.com/crs48/impulse-mirror/pull/148)
was merged as `e4b8278` after all seven hosted checks passed. The website's
GitHub links were verified live on all four pages before the existing repository
was made public. Anonymous access to the repository was verified.

Reviewed **2026-11-19**, starting from upstream `4951296` and the cleanup
branch `codex/open-source-readiness`. The code is already named
Impulse Mirror; the GitHub repository has now been renamed to
[`crs48/impulse-mirror`](https://github.com/crs48/impulse-mirror).

This is a source/configuration/history readiness review, not a penetration
test or a certification that every historical file is safe to publish.

On **2026-12-13**, the founders chose joint final authority under a BDFL-style
model, with foundation stewardship as a possible future option. The copyright
notice now names Christopher Smothers and Ananta Pandey. See
[GOVERNANCE.md](../GOVERNANCE.md); these decisions do not assign contributors'
copyrights or clear the remaining ownership/provenance checks. The verification
and dependency-audit results below are dated 2026-11-19.

On **2026-12-13**, the repository owner authorized merging PR #148 and making
the existing repository public, retaining its development history. This
supersedes the earlier hold on publication; it does not certify ownership or
complete the unchecked reviews below. A refreshed history scan found zero
standard-pattern findings across 1,024 commits. The website audit now reports
zero advisories after updating css-what to 8.1.0, and the four-page site build
passes with GitHub links in the homepage navigation and every page's footer.
The test harness now selects supported PostgreSQL 16. All seven hosted checks
passed on `0242ebe`: iOS tests and Release build, Mac build, server, site,
bench, conformance, and full-stack E2E. The iOS suite executed 645 tests with
one intentional skip and zero failures on retry. Its first run failed a
single-sample render-timing assertion; the unchanged commit passed on retry.

## Completed in this pass

- [x] Fetch current upstream changes before reviewing; preserve the existing
  local `Signing.xcconfig` bundle-ID edit outside the cleanup commits.
- [x] Rename the GitHub repository and local `origin`; keep it private during
  preparation, then publish it on 2026-12-13 after the owner's instruction.
  GitHub Pages already uses `impulsemirror.com`, so its configured domain does
  not need a rename; the public website returned HTTP 200 after the rename.
  The old authenticated repository URL resolves to the new name. The local
  workspace directory remains `attention-mirror`.
- [x] Add the user-selected MIT license and package license metadata.
- [x] Untrack 323 Xcode cache files and one editor database: **136.5 MiB**.
  Preserve local files and ignore future copies. This reduces the source tree,
  **not the existing Git history or full-clone size**.
- [x] Ignore local environment files, signing exports, and editor/build caches.
- [x] Remove the shared developer beta code and its hash from current tracked
  configuration. Update instructions that previously required keeping it there.
- [x] Replace the collaborator-specific signing example with generic placeholders.
  Public upstream signing identifiers remain in the release defaults; they are
  identifiers, not credentials. Contributors need their own device identities.
- [x] Replace a personal sandbox tester email in the archived launch runbook
  with an example address. Old commits still contain the original.
- [x] Use pnpm consistently; untrack the site's competing npm lockfile.
- [x] Change macOS CI jobs to disposable GitHub-hosted runners, set explicit
  read-only token permissions in test workflows, and disable persisted checkout
  credentials. Keep Pages' necessary deployment permissions.
- [x] Restrict the live canary to the upstream repo plus an explicit enable
  variable and HTTPS desk URL. Fresh builds never contact upstream by default.
- [x] Rewrite the README around the current free app, public export, contributor
  setup, and the distinction between shipping and experimental network behavior.
- [x] Add contribution and private vulnerability-reporting instructions.
- [x] Name both founders in the copyright notice and document joint governance,
  delegated maintainer roles, and a possible foundation handoff.
- [x] Link the README prominently to the website, App Store, and governance policy.

These workflow changes were merged in PR #148 while the repository was private.
The personal runner registration, local launch service, and local runner files
have been removed.

## Review checklist and remaining follow-ups

### 1. Remove access to the developer Mac

**Evidence:** at review time, the upstream repository had one online macOS
self-hosted runner. Both App CI and Weekly Review E2E previously selected it.

Changing the checked-in `runs-on` fields is only half the fix: a contributor
can propose a workflow that selects a still-registered runner. Workflow
approval is not a durable isolation boundary. GitHub specifically cautions
against self-hosted runners on public repositories in its
[secure-use guidance](https://docs.github.com/en/actions/reference/security/secure-use).

- [x] Merge and verify the hosted-runner workflows while the repo is private.
- [x] Unregister personal runner 21 and uninstall its local launch service.
  GitHub now reports zero repository runners; `launchctl` no longer lists the
  service. Older branches must adopt the hosted workflow files to run CI.
- [x] Verify the repository belongs to a personal account, so organization
  runner groups do not apply; no repository runner remains registered.
- [x] Before merging, require green App CI and labeled Weekly Review E2E
  checks on [PR #148](https://github.com/crs48/impulse-mirror/pull/148). The PR
  jobs select GitHub-hosted runners; local validation alone is insufficient.

### 2. Decide what history and private material to publish

**Evidence:** the beta code was deliberately committed in `Signing.xcconfig`;
old commits retain it and the removed caches. The repository also has 118
tracked documents at the reviewed baseline, including private-era planning,
operational details, personal names, and unshipped product directions.

Gitleaks 8.30.1, run with `git --log-opts='--all' --redact` after fetching all
configured remotes, reported **0 standard-pattern findings**, scanning 1,014
commits and about 14.12 MB of patch content. There were 1,212 reachable commits
across 213 local refs at that point (the scan's count differs from the total
including merges). The custom beta code was found manually, illustrating the
scanner's limit. A historical path inventory found no committed real `.env`,
`Signing.local.xcconfig`, `.p8`, `.p12`, or personal bench dataset/run directories;
`server/.env.example` is intentional.

- [ ] Retire the old beta code everywhere it was used. The current free Release
  default is blank, but internal builds may still use an ignored local hash.
  The local signing file has no beta hash configured at review time.
  This is a client-side feature latch, not server authorization; rotating it
  does not secure the pilot endpoint or revoke existing unlocked installs.
- [ ] Review planning docs, screenshots, fixture prose, and golden files for
  personal material. Confirm the reflection fixtures are synthetic or that
  their authors consent to publication. Do not infer this from plausible prose.
- [ ] Review author identities/emails in history and obtain the contributors'
  agreement to publication/licensing of material they own.
- [x] Scan current tracked-source archive and GitHub text with Gitleaks: zero
  standard-pattern findings across 7.05 MB of source text and 148 issue/PR
  bodies plus 3 conversation comments (no inline review comments). GitHub
  currently lists no releases or retained workflow artifacts.
- [ ] Review private prose, attachments, workflow logs, wiki, and refs outside
  the fetched set. Pattern scans do not establish consent or catch all secrets.
- [x] Choose the publication route: the owner authorized publishing the existing
  repository and its retained history on 2026-12-13. Removed caches, old planning
  revisions, author identities, and the former client beta code remain in that
  history. This choice does not revoke old credentials or establish asset rights.
- [x] Re-scan the exact tracked-source candidate, including archive/encoding
  decoding, and refresh the GitHub-text scan: zero standard-pattern findings.
  The merged source tree is identical to the checked candidate `0242ebe`.
  Asset provenance remains a separate, unchecked review below. No history was
  rewritten.

### 3. Make contributor builds independent of upstream production

- [x] Fresh Debug and Release builds start beta-locked. Explicit Debug launch
  overrides do not persist; existing stored unlocks remain intact.
- [x] Desk and corpus endpoints default to absent. Missing/invalid origins
  make no request, and an absent desk also prevents using a cached review key.
  Release permits HTTPS; Debug additionally accepts explicit loopback HTTP.
- [x] Add regression tests for endpoint parsing and no-request behavior.
- [x] Document the credential-free fake-service harness and how contributors
  configure their own backend in `server/README.md`.
- [x] Update README, security guidance, and developer contracts for these modes.
- [x] Inspect Railway configuration without exposing credentials or invoking a
  live key-minting endpoint. The deployed commit is `da14456b`; its pilot
  default is false, and production has no `PILOT_MODE` override. The configured
  weekly limit is $0.05. `PILOT_TOKEN` and `ALERT_WEBHOOK` are absent.
- [ ] Before enabling any public pilot: require an access-control decision,
  check provider account spending/auto-top-up limits, configure monitoring,
  and verify proxy/rate-limiter assumptions. The desk permits pilot issuance
  without a token when pilot mode is enabled; do not use the client beta code
  or an unpublished URL as authorization. No production settings were changed.

The core app needs no server. Research remains parked in Release. Internal
review builds deliberately send their inputs to OpenRouter; this is separate
from the free app's on-device privacy promise. No live inference or research
submission was performed during this preparation.

### 4. Update dependencies and assess advisories

The dependency backlog was upgraded and re-audited on 2026-11-19:

| Project | Before: critical / high / moderate / low | After |
|---|---|---|
| `server/` | 2 / 5 / 23 / 3 | 0 in every category |
| `lab/` | 2 / 8 / 7 / 1 | 0 in every category |
| `site/` | 1 / 19 / 22 / 9 | 0 in every category |

These are registry advisory counts, not independently demonstrated exploits
or a guarantee of safety. See [dependency maintenance](DEPENDENCIES.md) for
scoped transitive overrides and verification commands.

- [x] Upgrade the three dependency trees and refresh pnpm lockfiles.
- [x] Pass server/bench typechecks and tests, bench conformance, all nine bench
  browser checks, and the static site build after upgrading.
- [x] Add weekly Dependabot updates and blocking audits, including website PR CI.
- [x] Pin third-party GitHub Actions to the commit SHAs resolved from their
  upstream version tags; Dependabot maintains those pins.
- [x] Check the public security-advisory lists for Sentry Cocoa and TelemetryDeck
  SwiftSDK: neither listed a published advisory at review time. This is a
  narrower check than a complete audit of those SDKs.

### 5. Finish rights, attribution, and public-support checks

The MIT license now covers the project's original material; it does not
relicense third-party dependencies or establish ownership of every asset.

- [ ] Confirm ownership/provenance of root artwork, the app icon, website images,
  design screenshots, and fixture text. There are 88 raster images, including
  68 component snapshots and 6 onboarding mocks, plus 18 review JSON fixtures.
  No GPS tags were found; four JPEGs carry UUID/signature provenance metadata,
  which has been preserved. Decide how the name/logo may be used by forks.
- [x] Inventory installed production JavaScript license declarations; add
  `THIRD_PARTY_NOTICES.md`, exact Swift SDK notices as an app resource, and
  Inter's OFL text in the website's public assets.
- [x] Emit browser-dependency notices from both Vite builds and confirm Inter
  is present in the static output. Native notices are copied into both app
  resource phases. Public Apple verification certificates are not signing secrets.
- [ ] Review final release artifacts for complete attribution after any future
  dependency or packaging changes.
- [ ] Confirm `hello@impulsemirror.com` is monitored for support/security reports.
- [ ] Check the App Store link, Pages deployment/custom domain, Railway GitHub
  source integration, webhooks, and any checkout paths after the repo rename.
  Railway production and sandbox source integrations already point to
  `crs48/impulse-mirror`; their deployed hostnames are intentionally unchanged.
  GitHub redirects Git and repository links; other integration settings still
  need checking. See [GitHub's rename behavior](https://docs.github.com/en/repositories/creating-and-managing-repositories/renaming-a-repository).

Existing Railway hostnames and the local `attention_mirror` database fallback
are retained intentionally: renaming the app does not migrate a service or a
database. Use an explicit `DATABASE_URL` for a new local database. Frozen
prompts, migration history, and historical design records retain their old names.

## Follow-up polish

- [ ] Give retained historical docs a clear index and superseded status where
  needed. `docs/PRE_LAUNCH.md` and old runbooks are not a current release checklist.
  References to `docs/APP_STORE_FREE_LAUNCH.md` currently point to a missing file.
- [ ] Keep README/contributor examples tied to actual simulator names/toolchains;
  a newcomer may not have the same installed runtime as the maintainer.
- [x] Add an unsigned iOS Release simulator build to App CI to cover
  configuration-specific feature/network gates.
- [x] Enable GitHub vulnerability alerts and automated security-fix PRs.
- [x] Preserve the `main` rules requiring pull requests and preventing deletion
  and force-pushes. Enable secret scanning, push protection, and private
  vulnerability reporting after making the repository public.
- [ ] Define required status checks that account for path-filtered workflows.
- [ ] Stabilize the add-screen test's single cold/warm timing comparison on
  shared runners; retain its deterministic symbol-resolution assertion.

## Verification record

Checked in an isolated archive of the staged source, with no local signing file,
telemetry configuration, or personal datasets:

- [x] `scripts/gen.sh` generates the project and entitlements from a clean tree.
- [x] iOS tests: **645 executed, 1 skipped, 0 failures** on Xcode 27.2. The skipped
  test is the deliberately opt-in production desk canary.
- [x] Server frozen install, typecheck, and **89 tests** pass.
- [x] Bench frozen install, typecheck, **66 tests**, and production build pass.
- [x] Bench conformance: **18 documents**, request body, and reconstructed digests match.
- [x] Bench offline browser suite: **9 passed** after installing its matching Chromium.
- [x] Site frozen pnpm install and static build pass.
- [x] Updated workflows pass `actionlint` including shell checks.
- [x] macOS unsigned Debug build passes on the hosted PR runner after runtime changes.
- [x] iOS unsigned Release simulator build passes.
- [x] Full Postgres/fake-provider/simulator harness passes, including migrations,
  issuance, renewal, failure handling, receipts, SQL delivery sweeps, and log
  redaction. The harness now explicitly selects Debug when DerivedData also
  contains a Release app.
- [x] Confirm native notices are present in the built simulator app.

Not exercised here: physical-device Shortcuts, live production provisioning,
research submission, or App Store signing/upload. Hosted server/site/bench/Mac
checks passed; the live iOS/full-stack results are attached to
[PR #148](https://github.com/crs48/impulse-mirror/pull/148). The November review
performed no publication. The December 13 publication retained the existing
history; it did not upload a new App Store release.

```mermaid
flowchart TD
    A[Private preparation] --> B[Merge cleanup and verify hosted CI]
    B --> C[Unregister personal runner]
    B --> D[Isolate development services and update dependencies]
    B --> E[Review history, personal material, and asset rights]
    C --> F[Review exact publication candidate]
    D --> F
    E --> F
    F --> G[Make the chosen source and history public]
```

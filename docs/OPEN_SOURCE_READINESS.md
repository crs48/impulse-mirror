# Impulse Mirror open-source readiness

Reviewed **2026-11-19**, starting from upstream `4951296` and the cleanup
branch `codex/open-source-readiness`. **Keep the repository private until the
remaining publication gates below are resolved.** The code is already named
Impulse Mirror; the GitHub repository has now been renamed to
[`crs48/impulse-mirror`](https://github.com/crs48/impulse-mirror).

This is a source/configuration/history readiness review, not a penetration
test or a certification that every historical file is safe to publish.

## Completed in this pass

- [x] Fetch current upstream changes before reviewing; preserve the existing
  local `Signing.xcconfig` bundle-ID edit outside the cleanup commits.
- [x] Rename the GitHub repository and local `origin`; verify it remains private.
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
- [x] Restrict the scheduled production review canary to the upstream repo.
- [x] Rewrite the README around the current free app, public export, contributor
  setup, and the distinction between shipping and experimental network behavior.
- [x] Add contribution and private vulnerability-reporting instructions.

These workflow changes are local branch changes until merged. The existing
upstream self-hosted runner is still registered; see gate 1.

## Publication gates, in priority order

### 1. Remove access to the developer Mac

**Evidence:** at review time, the upstream repository had one online macOS
self-hosted runner. Both App CI and Weekly Review E2E previously selected it.

Changing the checked-in `runs-on` fields is only half the fix: a contributor
can propose a workflow that selects a still-registered runner. Workflow
approval is not a durable isolation boundary. GitHub specifically cautions
against self-hosted runners on public repositories in its
[secure-use guidance](https://docs.github.com/en/actions/reference/security/secure-use).

- [ ] Merge and verify the hosted-runner workflows while the repo is private.
- [ ] Unregister the repository's personal-machine runner in GitHub Settings →
  Actions → Runners, and retire its local service. Coordinate this after the
  workflow cutover so existing main-branch jobs are not stranded.
- [ ] Verify that no organization runner group grants this repository access
  to another persistent/private machine.
- [ ] Run App CI and a labeled Weekly Review E2E PR on hosted machines. Local
  validation cannot prove hosted simulator availability or runner permissions.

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
  This is a client-side feature latch, not server authorization; rotating it
  does not secure the pilot endpoint or revoke existing unlocked installs.
- [ ] Review planning docs, screenshots, fixture prose, and golden files for
  personal material. Confirm the reflection fixtures are synthetic or that
  their authors consent to publication. Do not infer this from plausible prose.
- [ ] Review author identities/emails in history and obtain the contributors'
  agreement to publication/licensing of material they own.
- [ ] Inspect GitHub issues, PR bodies/comments/attachments, workflow logs and
  artifacts, releases, wiki, and any refs outside the fetched set. They were
  **not** cleared by the local Git scan.
- [ ] Choose one publication route: retain history after review and any
  coordinated cleanup, or publish a clean source snapshot while keeping the
  development history private. A new public snapshot avoids shipping old build
  caches and private planning revisions. Neither route eliminates the need to
  retire exposed credentials.
- [ ] Re-scan the exact publication candidate, including binary/archive assets
  separately. Do not force-push rewritten shared history without coordination.

### 3. Make contributor builds independent of upstream production

**Evidence:**

- `ImpulseMirror/Core/ProBeta.swift` starts Debug builds unlocked.
- `ImpulseMirror/Review/ProvisionedKey.swift` defaults both configurations to
  the upstream Railway desk; Debug accepts an explicit test override.
- `ImpulseMirror/Core/ResearchContribution.swift` defaults to the upstream
  corpus. Its Release sender is gated off, but an explicit Debug opt-in can
  submit there.
- `server/src/env.ts` makes `PILOT_TOKEN` optional. A fresh pilot UUID is not
  proof of entitlement. The code describes caps and limits, but a local scan
  does not establish the current production configuration.

- [ ] Default development/fork builds to disabled or local service URLs. Make
  the weekly-review beta an explicit development opt-in, preserving any
  intentional behavior for existing released installations.
- [ ] Document how to run the optional backend with the developer's own
  provider account and database. Keep the core reflection app usable without it.
- [ ] Review production pilot access, spending limits, enabled routes, and
  proxy assumptions before source publication. Never rely on an unpublished
  URL or the beta UI code as the service's authorization mechanism.
- [ ] Verify privacy language for each supported build mode. The site's free-app
  promise does not describe Debug AI reviews that send reflections to OpenRouter.

The README now makes these distinctions explicit; it does not change the
runtime defaults. This pass deliberately did not contact the live key-minting
or corpus-ingest endpoints.

### 4. Update dependencies and assess advisories

`pnpm audit --json` on the three committed pnpm lockfiles returned these counts
on 2026-11-19. They are advisory counts, **not independently demonstrated
exploits in this app**; shared advisories can appear in more than one project.

| Project | Critical | High | Moderate | Low |
|---|---:|---:|---:|---:|
| `server/` | 2 | 5 | 23 | 3 |
| `lab/` | 2 | 8 | 7 | 1 |
| `site/` | 1 | 19 | 22 | 9 |

Prioritize the server's runtime dependencies and contributor build/test tools.
Representative findings include [Drizzle SQL identifier escaping](https://github.com/advisories/GHSA-gpj5-g38j-94v9),
[Happy DOM's VM escape](https://github.com/advisories/GHSA-37j7-fg3j-429f),
and [Astro's AVIF image processing issue](https://github.com/advisories/GHSA-26w7-cxv4-gfx2).
The site deploys static files to Pages, so a server-side Astro advisory is not
by itself evidence that the deployed site exposes that server path. Build-time
image handling still deserves review. Happy DOM and Tinypool are test tooling,
which reinforces the need for isolated CI.

- [ ] Upgrade and triage each project's dependencies in a dedicated change;
  some fixes require major versions, so avoid a blind audit-fix command.
- [ ] Re-run typechecks, unit tests, bench conformance, bench browser tests, and
  the site build after upgrades. Assess Swift package advisories separately;
  the pnpm audits do not cover Sentry Cocoa or TelemetryDeck's Swift SDK.
- [ ] Add dependency update automation and a blocking policy after the backlog
  is triaged. App CI currently makes the bench audit advisory with `|| true`.
- [ ] Pin third-party GitHub Actions to reviewed commit SHAs and establish an
  update mechanism. Current workflows still use version tags.

### 5. Finish rights, attribution, and public-support checks

The MIT license now covers the project's original material; it does not
relicense third-party dependencies or establish ownership of every asset.

- [ ] Confirm ownership/provenance of root artwork, the app icon, website images,
  design screenshots, and fixture text. Decide how the Impulse Mirror name/logo
  may be used by forks.
- [ ] Inventory third-party licenses and preserve required notices in distributed
  binaries: Swift packages, JavaScript packages, the self-hosted Inter font,
  and bundled Apple root certificates under `server/certs/` deserve explicit
  treatment. Public verification certificates are not private signing keys.
- [ ] Confirm `hello@impulsemirror.com` is monitored for support/security reports.
- [ ] Check the App Store link, Pages deployment/custom domain, Railway GitHub
  source integration, webhooks, and any checkout paths after the repo rename.
  GitHub redirects Git and repository links, but external integration settings
  still need checking. See [GitHub's rename behavior](https://docs.github.com/en/repositories/creating-and-managing-repositories/renaming-a-repository).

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
- [ ] Add ongoing Release build coverage. Existing app CI builds Debug; this
  matters because several feature/network gates depend on `#if DEBUG`.
- [ ] Configure public-repo branch protection, required checks, dependency alerts,
  and secret scanning/push protection where available. No settings were enabled
  or visibility changed in this review.

## Verification record

Checked in an isolated archive of the staged source, with no local signing file,
telemetry configuration, or personal datasets:

- [x] `scripts/gen.sh` generates the project and entitlements from a clean tree.
- [x] iOS tests: **639 executed, 1 skipped, 0 failures** on Xcode 27.2. The skipped
  test is the deliberately opt-in production desk canary.
- [x] Server frozen install, typecheck, and **89 tests** pass.
- [x] Bench frozen install, typecheck, **66 tests**, and production build pass.
- [x] Bench conformance: **18 documents**, request body, and reconstructed digests match.
- [x] Site frozen pnpm install and static build pass.
- [x] Updated workflows pass `actionlint` including shell checks.
- [x] macOS unsigned Debug build passes.
- [x] iOS unsigned Release simulator build passes.

Not exercised here: physical-device Shortcuts, live production provisioning,
research submission, App Store signing/upload, hosted GitHub workflow execution,
or the full Postgres/simulator E2E harness. No history rewrite or public release
was performed.

```mermaid
flowchart TD
    A[Current private repository] --> B[Merge cleanup and verify hosted CI]
    B --> C[Unregister personal runner]
    B --> D[Isolate development services and update dependencies]
    B --> E[Review history, personal material, and asset rights]
    C --> F[Review exact publication candidate]
    D --> F
    E --> F
    F --> G[Make the chosen source and history public]
```

# Dependency maintenance

Each JavaScript project owns its `package.json` and `pnpm-lock.yaml`. Use
pnpm 10.11.1 and commit both when updating. Dependabot checks these projects
and pinned GitHub Actions weekly; CI rejects any reported dependency advisory.
Audit results are time-sensitive and do not prove that code is vulnerability-free.

## Temporary transitive overrides

- `server`: Drizzle Kit's deprecated `@esbuild-kit/core-utils` pins esbuild
  0.18. The override selects the patched 0.25 line; verify the TypeScript
  configuration loader and database migrations with the fake-service harness.
  Remove this when Drizzle Kit no longer brings that obsolete dependency.
- `server`: Vite is an explicit development dependency to prevent Vitest's
  resolved peer from retaining an older vulnerable version.
- `site`: unifont pins undici; the override stays within undici 8 and takes its
  security fixes. Vite's esbuild and source-map-js also need patched transitive
  resolutions. Revisit these overrides on the next upstream upgrade.
- `site`: SVGO and css-select still request css-what 7. Override both to the
  patched 8.1 line for the December 2026 selector parsing/serialization
  advisories. Verify SVG optimization and the site build when changing this;
  remove the overrides once those upstream dependencies require css-what 8.1+.

## Verification after updates

```sh
pnpm -C server typecheck
pnpm -C server test
pnpm -C server build
pnpm -C lab typecheck
pnpm -C lab test
pnpm -C lab build
pnpm -C lab conformance
pnpm -C lab exec playwright install chromium
pnpm -C lab e2e
pnpm -C site build
pnpm -C server audit --audit-level low
pnpm -C lab audit --audit-level low
pnpm -C site audit --audit-level low
```

For changes to the desk, migrations, or app-to-desk contract, also run
`scripts/verify-weekly-review.sh` with disposable local services. For native
SDK changes, regenerate the Xcode project, run iOS tests, and build both the
macOS app and an iOS Release simulator app. JavaScript audits do not cover
Swift packages or GitHub Actions.

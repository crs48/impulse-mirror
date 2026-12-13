# Contributing to Impulse Mirror

Start with the build instructions in [README.md](README.md). Use your own
signing identity for physical devices; simulator builds do not need one.
Use synthetic reflections, local fake services, and the bench's `?fake=1`
mode while developing. Never include personal exports or credentials in a PR.

Before changing persistence or interception, read [CLAUDE.md](CLAUDE.md).
SwiftData schema changes need a versioned migration; existing Shortcuts
catalog keys and stored identifiers must stay stable. Parked features are
documented there and should not be removed as incidental cleanup.

Keep changes focused. Prefer functional, declarative code and conventional
commit messages. Explain the problem, resulting behavior, and checks run in
the PR. Add regression coverage when changing behavior; documentation-only
edits do not need new tests. Update checklist items in a plan as work lands.

Run the checks for the area you changed, as listed in the README. Use pnpm's
frozen lockfile installs in `site/`, `lab/`, and `server/`. For changes to the
review request or digest, run the conformance check as well as Swift tests.
The full weekly-review harness uses temporary Postgres and fake provider
services; read its script before running it on a development machine.

Report bugs with the issue template. For substantial changes, open an issue
describing the proposal before implementing it. Historical exploration docs
provide context, but a new contributor does not need to reproduce their format
to start a conversation. Report security problems privately as described in
[SECURITY.md](SECURITY.md).

Christopher Smothers and Ananta Pandey share final authority over the official
project. Contributions are welcome; maintainer roles and decision-making
authority are explicitly delegated under [GOVERNANCE.md](GOVERNANCE.md).
Submitting a contribution does not automatically grant a governance role,
voting rights, or control over the project.

Contributions to original project code are made under the [MIT license](LICENSE).
Only submit material you have the right to contribute, and retain notices for
third-party code or assets you introduce. Contributors retain whatever copyright
they hold in their contributions unless they separately assign it in writing.
Neither a merged PR nor the governance policy is a copyright assignment.

# Reporting a vulnerability

Please report suspected vulnerabilities privately to
[hello@impulsemirror.com](mailto:hello@impulsemirror.com). Include the affected
commit or app version, a minimal reproduction using synthetic data, and the
impact you observed. Do not put credentials, personal reflections, data exports,
or a working exploit against the production service in a public issue.

This project is maintained without a guaranteed security-response timeline.
Reports concerning the current default branch or distributed app are welcome.

## Development boundaries

- Public contributor workflows must run on disposable hosted runners, never
  on a maintainer's personal machine. Remove upstream self-hosted runner
  registrations before opening the repository.
- Keep signing keys, `.env` files, personal exports, beta codes, and service
  tokens outside git. Public bundle IDs and App Group IDs are not credentials.
- Do not use production reflection data or upstream service credentials in
  tests. Debug builds currently have production endpoint defaults; see the
  [readiness checklist](docs/OPEN_SOURCE_READINESS.md) before enabling the beta.
- If a credential enters Git history, revoke or rotate it. Deleting the latest
  copy does not remove previous commits or invalidate an exposed credential.

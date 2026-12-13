# Third-party material

The project-level MIT license applies to original Impulse Mirror code.
Dependencies, fonts, certificates, and other third-party material keep their
own licenses and notices. This inventory does not establish ownership of the
project artwork or permission to use another app's branding.

## Apple app

[Sentry Cocoa 9.23.0](https://github.com/getsentry/sentry-cocoa) uses MIT and
includes additional third-party notices. [TelemetryDeck SwiftSDK 2.14.1](https://github.com/TelemetryDeck/SwiftSDK)
ships its own modified MIT text. Exact notices from the resolved packages are
copied to [ThirdPartyNotices.txt](ImpulseMirror/Resources/ThirdPartyNotices.txt)
and included as a resource in both app bundles. Update these copies whenever
`project.yml` changes either package version.

## Website and JavaScript projects

The website self-hosts Inter from `@fontsource-variable/inter` under SIL Open
Font License 1.1. Its full notice is in
[site/public/licenses/Inter-OFL.txt](site/public/licenses/Inter-OFL.txt), which
is copied into the published site. Preserve package license files when
redistributing JavaScript dependencies or containers. To inventory installed
production dependency declarations after a frozen install:

```sh
pnpm -C site licenses list --prod
pnpm -C lab licenses list --prod
pnpm -C server licenses list --prod
```

The November 2026 inventory includes MIT, Apache-2.0, ISC, and BSD packages.
The website's build pipeline also includes libvips under LGPL-3.0-or-later and
Lightning CSS under MPL-2.0; these are build tools, not app code covered by the
project MIT license. A license inventory is not a substitute for checking the
actual files included in a binary or website release. Both website and bench builds emit `licenses/browser-dependencies.md` from
the dependencies actually bundled by Vite. Inspect those notices alongside
the app resources when preparing distribution artifacts.

## Apple verification certificates

`server/certs/` contains Apple's public root certificates for validating
StoreKit signatures, not private signing keys. Obtain replacements from
[Apple's certificate authority](https://www.apple.com/certificateauthority/)
and retain their provenance. The project MIT license does not relicense them.

## Images and sample text

The app icon, root artwork, onboarding mocks, snapshot images, and reflection
fixtures require provenance/consent review before publication. Other apps'
names, icons, and logos in screenshots are third-party branding. Their
appearance does not make them part of the project's MIT grant. Keep this
review separate from the code-license choice.

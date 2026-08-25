# Weekly report study — design import

Imported 2026-08-25 from the Claude Design project
[Impulse Mirror App Design](https://claude.ai/design/p/47ad77af-84cc-45dd-9071-de63db9799eb?file=Impulse+Mirror+Weekly+Report.dc.html)
for exploration 0081.

- `Impulse Mirror Weekly Report.dc.html` — four boards: the week-1 study
  flow (baseline questions → Sunday-night closing questions → the long-scroll
  report), the reason sort (list + buttons + undo, not swiping), the sorted
  report variant, and the same skeleton rendered through three family
  overlays (instagram / hinge / claude).
- `ios-frame.jsx` — the iOS 26 device-frame components the boards render in.
- `support.js` — the Claude Design `.dc.html` runtime (generated; do not edit).

The `.dc.html` file expects `window.React`/`ReactDOM` to exist before
`support.js` runs, so double-clicking it locally shows nothing — view it in
the design project, or read the markup directly (the screens are plain
HTML/JSX with `{{ slot }}` placeholders).

The design project also holds `Impulse Mirror Onboarding.dc.html`,
`Impulse Mirror Compare.dc.html`, and `Impulse Mirror System.dc.html`,
not imported here.

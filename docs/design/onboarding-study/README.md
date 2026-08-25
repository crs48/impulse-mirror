# Study onboarding — design import

Imported 2026-08-25 from the Claude Design project
[Impulse Mirror App Design](https://claude.ai/design/p/47ad77af-84cc-45dd-9071-de63db9799eb?file=Impulse+Mirror+Onboarding.dc.html)
for exploration 0082.

- `Impulse Mirror Onboarding.dc.html` — one board, eight screens: the
  five-step study funnel. Step 1 pick one app (top six + full-catalog sheet
  with "Request an app"), Step 2 the live in-app demo mirror (DEMO sticker,
  working mic/chips/typing → Saved → the count screen), Step 3 the tailored
  baseline survey (Instagram and Claude variants shown), Step 4 the purchase
  screen (`{{ price }}` default $14.99 first study, `{{ repeatPrice }}`
  $9.99 repeats, "Nothing auto-renews", sample-report peek, decline = "Not
  yet — keep exploring"). Step 5 (automation setup) is referenced by the
  step counter but not drawn in this board.

The board renders inside the shared device frame; `ios-frame.jsx` and
`support.js` live beside the sibling import in
[../weekly-report-study/](../weekly-report-study/) and are not duplicated
here. Like all `.dc.html` files, it needs the design project's React runtime
to render — read the markup directly or view it in the project.

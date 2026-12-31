"""Check the catalog's URL schemes on a real iPhone (0061).

A URL scheme is a claim about someone else's app, and it decays without telling
us: the app ships an update, renames its scheme, and every "Open <app>" tap in
Impulse Mirror silently does nothing. `openURL` reports the failure and
`FailureCode.targetOpenFailed` records it, but that only surfaces drift *after*
a user has hit it. This is how you find it first.

The August 2026 audit is what the tool is for. Of the 33 schemes shipping at
the time, it reported **three dead** — Apple News, Temu and Shein — and nobody
had touched them; the apps had. That is what a catalog with no re-checking
looks like after a year. One correction since (2026-09-06): `applenews://` was
alive all along — a false FAILED from this very page (the 2500ms timer fires
on a slow open; see the marking caveats below) — so a reported death deserves
one manual re-tap before anyone acts on it.

WHAT IT READS

`SchemeRegistry.swift`, and nothing else, so the page cannot drift from what
ships:

  - **New** addresses nobody has tapped yet, first (0094): entries with an
    empty `verifiedOn`, and wishlist lines marked `guess:`.
  - **Shipping** entries, with the date each was last confirmed. Sorted oldest
    first, because staleness is the thing you are hunting.
  - **Wanted** entries, parsed out of the wishlist comment, each showing the
    candidate that was tried and failed. Re-testing one is how it graduates.

USAGE

    python3 scripts/check-schemes.py > /tmp/schemes.html

Then AirDrop it to the phone, or serve it to the phone over the LAN:

    python3 -m http.server 8731 --bind 0.0.0.0 --directory /tmp
    # then open http://<your-mac's-LAN-IP>:8731/schemes.html

Walk the list, tap every row, hit "Copy results", and paste them back. Marks:

    OPENED   app installed, scheme launched it   -> ships, with today's date
    FAILED   app installed, scheme errored       -> the scheme is dead or wrong
    SKIPPED  app not installed                   -> unknowable here

SKIPPED exists because Safari gives the same "address is invalid" error whether
the scheme is wrong or the app is merely absent, so a tap only proves something
with the app installed.

Rows badged "universal link" are https entries for apps that ship no scheme
(Grok was the first). Their tap semantics invert: with the app installed the
tap opens it (OPENED); without it, Safari loads the website instead of
erroring -- that is the failure mode, so landing on the site is never a pass. For those, read the truth out of the app itself: Apple
Configurator downloads the IPA to a Mac, and `CFBundleURLSchemes` in its
`Info.plist` is the app declaring its own schemes.

FEEDING RESULTS BACK

The results are a list of `Name: MARK` lines. Promoting a wanted app is a
three-line edit to `SchemeRegistry.swift`: add the `Entry` with today's
`verifiedOn`, delete its wishlist line, and add its `AppCode` case (plus the
server's `APP_CODES` and the `cells_app_closed` CHECK, which
`corpus.test.ts` will fail loudly about if you forget).
"""

import html
import re
import sys
from pathlib import Path

REGISTRY = Path(__file__).resolve().parent.parent / "ImpulseMirror/Core/SchemeRegistry.swift"

# `aliases:` is optional and always last (0065).
ENTRY_RE = re.compile(
    r'Entry\(key: "[^"]+", name: "([^"]+)", scheme: "([^"]*)", verifiedOn: "([^"]*)", '
    r'symbol: "[^"]*", category: \.(\w+)(?:, aliases: \[[^\]]*\])?\)'
)
# Any catalog row, whatever its labels are. The count in `read_catalog` must not
# share ENTRY_RE's idea of an Entry: it used to look for the same first label, so
# when 0091 put `key:` ahead of `name:` both found nothing, 0 matched 0, and the
# page listed no shipped app at all until 0094.
ROW_RE = re.compile(r"^\s+Entry\(", re.M)
# Wishlist lines look like:  //   Temu                       tried: temu://
# or, while nobody has tapped the candidate, `guess:` in place of `tried:`.
WANTED_RE = re.compile(r"^    //   (\S.*?)\s+(tried|guess): (\S+)$", re.M)


def read_catalog(source: str):
    """(verified, wanted) — the two halves of the page, from the one source."""
    verified = [
        {"name": n, "scheme": s, "on": on, "category": c}
        for n, s, on, c in ENTRY_RE.findall(source)
    ]
    wanted = [{"name": n, "scheme": s, "tapped": how == "tried"}
              for n, how, s in WANTED_RE.findall(source)]
    # Oldest verification first: the whole point is finding what has gone stale.
    # Both regexes are pinned to the exact shape of a line in SchemeRegistry,
    # and that coupling has already broken once: inserting `verifiedOn` between
    # `scheme` and `symbol` silently reset 33 symbols in the generator that fed
    # this file. Here the same drift would render a blank page, which reads as
    # "nothing to check" rather than "the parser is broken". Fail loudly.
    expected = len(ROW_RE.findall(source))
    if not verified or len(verified) != expected:
        sys.exit(f"parsed {len(verified)} of {expected} Entry lines from "
                 f"SchemeRegistry.swift — the Entry format has drifted from "
                 f"ENTRY_RE. Exact, not a threshold: a one-row loss is silent "
                 f"to any looser check, and it has happened (0088 review: an "
                 f"extra Entry argument silently dropped a single row).")
    if not wanted:
        sys.exit("parsed no wishlist entries — the comment format has probably "
                 "changed and WANTED_RE with it (if the wishlist is genuinely "
                 "empty, delete this check)")

    verified.sort(key=lambda e: (e["on"], e["name"]))
    wanted.sort(key=lambda e: e["name"])
    return verified, wanted


PAGE = """<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Scheme check</title>
<style>
  :root {{
    --paper:#FBFAF7; --card:#FFF; --ink:#1D1D1F;
    --secondary:rgba(60,60,67,.55); --tertiary:rgba(60,60,67,.45);
    --rule:rgba(60,60,67,.12); --ok:#2D6A4F; --bad:#9B2226; --skip:#6C6A66;
  }}
  @media (prefers-color-scheme: dark) {{
    :root {{
      --paper:#171614; --card:#211F1C; --ink:#F4F1EA;
      --secondary:rgba(235,230,218,.55); --tertiary:rgba(235,230,218,.40);
      --rule:rgba(235,230,218,.10); --ok:#74C69D; --bad:#E5989B; --skip:#9A968F;
    }}
  }}
  * {{ box-sizing:border-box; -webkit-tap-highlight-color:transparent; }}
  body {{ margin:0; background:var(--paper); color:var(--ink);
    font:17px/1.4 -apple-system,BlinkMacSystemFont,system-ui,sans-serif;
    padding:16px 16px calc(96px + env(safe-area-inset-bottom)); }}
  h1 {{ font-size:26px; letter-spacing:-.4px; margin:8px 0 2px; }}
  .lede {{ color:var(--secondary); font-size:15px; margin:0 0 20px; }}
  h2 {{ font-size:15px; font-weight:600; color:var(--secondary); margin:26px 0 8px; }}
  .card {{ background:var(--card); border-radius:20px; overflow:hidden; }}
  .row {{ display:flex; align-items:center; gap:12px; padding:12px 14px;
    min-height:60px; border-bottom:1px solid var(--rule); }}
  .row:last-child {{ border-bottom:0; }}
  .go {{ flex:1; text-decoration:none; color:inherit; display:block; }}
  .name {{ font-weight:500; }}
  .scheme {{ font:12px/1.3 ui-monospace,Menlo,monospace; color:var(--tertiary);
    word-break:break-all; }}
  .meta {{ font-size:10px; text-transform:uppercase; letter-spacing:.6px; color:var(--tertiary); }}
  .meta.stale {{ color:var(--bad); opacity:.8; }}
  .state {{ font-size:22px; width:38px; height:38px; line-height:38px; text-align:center;
    border-radius:10px; background:rgba(127,127,127,.08); }}
  .skip {{ border:1px solid var(--rule); background:transparent; color:var(--secondary);
    border-radius:999px; padding:7px 11px; font-size:12px; }}
  .bar {{ position:fixed; left:0; right:0; bottom:0; background:var(--card);
    border-top:1px solid var(--rule);
    padding:12px 16px calc(12px + env(safe-area-inset-bottom));
    display:flex; gap:10px; align-items:center; }}
  .count {{ flex:1; font-size:13px; color:var(--secondary); }}
  button.primary {{ background:var(--ink); color:var(--paper); border:0;
    border-radius:999px; padding:12px 18px; font-size:15px; font-weight:600; }}
  button.ghost {{ background:transparent; border:0; color:var(--secondary); font-size:14px; }}
</style></head><body>

<h1>Scheme check</h1>
<p class="lede">{lede}</p>

{body}

<div id="out" style="display:none">
  <p class="lede">Select all and copy, then paste it back.</p>
  <textarea id="outbox" readonly rows="8"
    style="width:100%;font:12px ui-monospace,Menlo,monospace;padding:10px;
           border-radius:12px;border:1px solid var(--rule);background:var(--card);
           color:var(--ink);-webkit-user-select:all;user-select:all"></textarea>
</div>

<div class="bar">
  <span class="count" id="count"></span>
  <button class="ghost" onclick="reset()">Reset</button>
  <button class="primary" onclick="copyOut()">Copy results</button>
</div>

<script>
const KEY = 'scheme-check-v2';
let results = JSON.parse(localStorage.getItem(KEY) || '{{}}');
let pending = null, pendingAt = 0, timer = null;
const LAUNCH_WINDOW = 8000;   // a tap only explains a backgrounding this soon after

function mark(name, state) {{
  results[name] = state;
  localStorage.setItem(KEY, JSON.stringify(results));
  render();
}}

// A working scheme backgrounds Safari. `pending` is bounded and cleared on both
// transitions: leaving it armed meant the next unrelated backgrounding marked a
// stale row as opened.
document.addEventListener('visibilitychange', () => {{
  if (document.hidden && pending && Date.now() - pendingAt < LAUNCH_WINDOW) {{
    clearTimeout(timer);
    mark(pending, 'OPENED');
  }}
  pending = null;
}});

// The timeout marks FAILED *provisionally* and keeps `pending`: iOS raises a
// native "Open in <App>?" confirmation first, and the page stays visible the
// whole time it is up, so the timer often fires while the user is still reading
// it. If they then confirm, visibilitychange upgrades the row.
function tap(name) {{
  pending = name;
  pendingAt = Date.now();
  clearTimeout(timer);
  timer = setTimeout(() => {{ if (pending === name) mark(name, 'FAILED'); }}, 2500);
}}

// Tap a row's mark to correct it by hand. The auto-detect never has to be
// perfect because this exists.
const CYCLE = ['OPENED', 'FAILED', 'SKIPPED', ''];
function cycle(name, ev) {{
  ev.stopPropagation();
  const next = CYCLE[(CYCLE.indexOf(results[name] || '') + 1) % CYCLE.length];
  if (next) mark(name, next);
  else {{ delete results[name]; localStorage.setItem(KEY, JSON.stringify(results)); render(); }}
}}

function render() {{
  let done = 0;
  document.querySelectorAll('[data-app]').forEach(el => {{
    const s = results[el.dataset.app];
    const cell = el.querySelector('.state');
    cell.textContent = s === 'OPENED' ? '\\u2705' : s === 'FAILED' ? '\\u274C' : s === 'SKIPPED' ? '\\u2014' : '';
    cell.style.color = s === 'OPENED' ? 'var(--ok)' : s === 'FAILED' ? 'var(--bad)' : 'var(--skip)';
    if (s) done++;
  }});
  document.getElementById('count').textContent =
    done + ' / ' + document.querySelectorAll('[data-app]').length + ' checked';
}}

// Three attempts deep on purpose. `navigator.clipboard` does not exist outside a
// secure context, and this page is usually served over plain HTTP on the LAN --
// so calling it throws synchronously, before any promise exists for a .catch.
function copyOut() {{
  const lines = [];
  document.querySelectorAll('[data-app]').forEach(el => {{
    const n = el.dataset.app;
    lines.push(n + ': ' + (results[n] || 'UNTESTED'));
  }});
  const text = lines.join('\\n');
  const done = () => alert('Copied ' + lines.length + ' results. Paste them back.');
  if (navigator.clipboard && window.isSecureContext) {{
    navigator.clipboard.writeText(text).then(done).catch(() => reveal(text));
    return;
  }}
  try {{
    const ta = document.createElement('textarea');
    ta.value = text; ta.setAttribute('readonly', '');
    ta.style.position = 'fixed'; ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select(); ta.setSelectionRange(0, text.length);
    const ok = document.execCommand('copy');
    document.body.removeChild(ta);
    if (ok) {{ done(); return; }}
  }} catch (e) {{ /* fall through */ }}
  reveal(text);
}}

function reveal(text) {{
  document.getElementById('out').style.display = 'block';
  const box = document.getElementById('outbox');
  box.value = text; box.focus(); box.setSelectionRange(0, text.length);
  box.scrollIntoView({{ block: 'center' }});
}}

function reset() {{
  if (confirm('Clear all results?')) {{ results = {{}}; localStorage.removeItem(KEY); render(); }}
}}

render();
</script>
</body></html>
"""


def rows(items, meta) -> str:
    out = []
    for e in items:
        name = html.escape(e["name"])
        out.append(
            f"<div class='row' data-app=\"{name}\">"
            f"<a class='go' href='{html.escape(e['scheme'])}' onclick=\"tap('{name}')\">"
            f"<div class='name'>{name}</div>"
            f"<div class='scheme'>{html.escape(e['scheme'])}</div>"
            f"{meta(e)}</a>"
            f"<button class='skip' onclick=\"mark('{name}','SKIPPED')\">skip</button>"
            f"<div class='state' onclick=\"cycle('{name}',event)\"></div></div>"
        )
    return "".join(out)


def is_universal_link(e) -> bool:
    return e["scheme"].startswith("https://") or e["scheme"].startswith("http://")


def build(source: str) -> str:
    verified, wanted = read_catalog(source)

    def verified_meta(e):
        # A universal link reads differently on the phone than a scheme does:
        # with the app installed a cross-site tap opens the app (mark OPENED);
        # WITHOUT it, Safari just loads the website -- which is the failure
        # mode, not a pass. Landing on the site never counts as OPENED.
        badge = " &middot; universal link" if is_universal_link(e) else ""
        return f"<div class='meta'>verified {html.escape(e['on'])}{badge}</div>"

    def new_meta(e):
        badge = " &middot; universal link" if is_universal_link(e) else ""
        what = "in the catalog" if "on" in e else "a guess"
        # This page is open in the very browser that address opens, so nothing
        # leaves the screen for the page to notice.
        here = (" &middot; not from this page: use the app, or an Open URLs action in Shortcuts"
                if e["name"] == "Safari" else "")
        return f"<div class='meta stale'>{what}, never tapped{badge}{here}</div>"

    def wanted_meta(_):
        return "<div class='meta stale'>candidate &mdash; tried and failed</div>"

    new = ([e for e in verified if not e["on"]]
           + [e for e in wanted if not e["tapped"]])
    verified = [e for e in verified if e["on"]]
    wanted = [e for e in wanted if e["tapped"]]

    body = []
    if new:
        body.append(f"<h2>Start here &middot; {len(new)} new &middot; never tapped</h2>")
        body.append(f"<div class='card'>{rows(new, new_meta)}</div>")
    if verified:
        body.append(f"<h2>Shipping &middot; {len(verified)} &middot; oldest first</h2>")
        body.append(f"<div class='card'>{rows(verified, verified_meta)}</div>")
    if wanted:
        body.append(f"<h2>Wanted &middot; {len(wanted)} &middot; no confirmed scheme</h2>")
        body.append(f"<div class='card'>{rows(wanted, wanted_meta)}</div>")

    lede = ("Tap a row to open it. Not installed? Hit <b>skip</b> — a tap proves "
            "nothing without the app. Tap the mark on the right to correct any row.")
    return PAGE.format(lede=lede, body="\n".join(body))


if __name__ == "__main__":
    if not REGISTRY.exists():
        sys.exit(f"cannot find {REGISTRY}")
    print(build(REGISTRY.read_text()))

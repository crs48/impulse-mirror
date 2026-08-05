"""Generate the URL-scheme testbed page (0061, section H).

Every candidate scheme for the expanded catalog has to be opened on a real
iPhone before it ships, because there is no other way to know. A scheme is
undocumented by nature, and the two failure modes are indistinguishable from
the outside: tapping `royalmatch://` without Royal Match installed fails
exactly the way tapping a *wrong* scheme with it installed fails. Safari says
"the address is invalid" either way, and there is no App Store fallback for a
custom scheme the way there is for a universal link.

So the run has three outcomes, not two, and the page collects all three:

    OPENED   app installed, scheme launched it   -> ships
    FAILED   app installed, scheme errored       -> the guess is wrong
    SKIPPED  app not installed                   -> unknowable here; IPA route

The `?` rows below carry name-guesses. That is deliberate and does not
contradict the no-guessing rule: guesses are what this page exists to kill.
Only OPENED entries earn a place in SchemeRegistry.

Usage:

    python3 scripts/scheme-testbed.py > /tmp/testbed.html
    # AirDrop to the phone, or:
    python3 -m http.server 8000 --directory /tmp    # then visit from Safari

Then walk the list, tap every row, and hit "Copy results" at the end.
"""

# (name, scheme, tier) — tier is provenance, shown on the page so the tester
# knows how much to trust a row before tapping it:
#   ship  already in SchemeRegistry, never systematically re-verified
#   high  confirmed from a vendor doc or a maintained source
#   med   commonly cited; plausible
#   guess derived from the app name because nothing public exists. Most of
#         these are expected to FAIL, and that is a useful result.
CATALOG: list[tuple[str, list[tuple[str, str, str]]]] = [
    ("Social & feed", [
        ("Instagram", "instagram://", "ship"),
        ("TikTok", "tiktok://", "ship"),
        ("X", "twitter://", "ship"),
        ("Reddit", "reddit://", "ship"),
        ("Facebook", "fb://", "ship"),
        ("Threads", "barcelona://", "ship"),
        ("Snapchat", "snapchat://", "ship"),
        ("Pinterest", "pinterest://", "ship"),
        ("LinkedIn", "linkedin://", "ship"),
        ("Tumblr", "tumblr://", "ship"),
        ("BeReal", "bereal://", "ship"),
        ("Nextdoor", "nextdoor://", "med"),
        ("Quora", "quora://", "med"),
        ("RedNote", "xhsdiscover://", "high"),   # device-confirmed 2026-08-03
        ("Bluesky", "bluesky://", "guess"),
        ("Mastodon", "mastodon://", "guess"),
    ]),
    ("Video & streaming", [
        ("YouTube", "youtube://", "ship"),
        ("Netflix", "nflx://", "ship"),
        ("Twitch", "twitch://", "ship"),
        ("Disney+", "disneyplus://", "ship"),
        ("Hulu", "hulu://", "high"),
        ("Vimeo", "vimeo://", "high"),
        ("Apple TV", "videos://", "med"),
        ("Prime Video", "aiv://", "med"),
        ("Max", "hbomax://", "med"),
        ("Crunchyroll", "crunchyroll://", "med"),
        ("Plex", "plex://", "med"),
        ("Peacock", "peacock://", "guess"),
        ("Paramount+", "paramountplus://", "guess"),
        ("Kick", "kick://", "guess"),
        ("Tubi", "tubitv://", "guess"),
    ]),
    ("Music & audio", [
        ("Spotify", "spotify://", "ship"),
        ("Apple Music", "music://", "high"),
        ("SoundCloud", "soundcloud://", "med"),
        ("Audible", "audible://", "med"),
        ("Overcast", "overcast://", "med"),
        ("Tidal", "tidal://", "med"),
        ("Pandora", "pandora://", "med"),
        ("YouTube Music", "youtubemusic://", "guess"),
        ("Pocket Casts", "pktc://", "guess"),
        ("Amazon Music", "amazonmusic://", "guess"),
    ]),
    ("Messaging", [
        ("WhatsApp", "whatsapp://", "ship"),
        ("Messenger", "fb-messenger://", "ship"),
        ("Telegram", "tg://", "ship"),
        ("Discord", "discord://", "ship"),
        ("Slack", "slack://", "ship"),
        ("iMessage", "sms://", "ship"),
        ("Signal", "sgnl://", "high"),
        ("Viber", "viber://", "high"),
        ("Teams", "msteams://", "high"),
        ("WeChat", "weixin://", "high"),
        ("LINE", "line://", "med"),
        ("KakaoTalk", "kakaotalk://", "med"),
        ("GroupMe", "groupme://", "guess"),
    ]),
    ("Mail", [
        ("Gmail", "googlegmail://", "high"),
        ("Outlook", "ms-outlook://", "high"),
        ("Spark", "readdle-spark://", "high"),
        ("Proton Mail", "protonmail://", "high"),
        ("Yahoo Mail", "ymail://", "high"),
        ("Fastmail", "fastmail://", "high"),
        ("Apple Mail", "message://", "med"),
        ("Superhuman", "superhuman://", "guess"),
        ("HEY", "hey://", "guess"),
    ]),
    ("AI & chat", [
        ("ChatGPT", "chatgpt://", "guess"),
        ("Claude", "claude://", "guess"),
        ("Gemini", "gemini://", "guess"),
        ("Grok", "grok://", "guess"),
        ("Perplexity", "perplexity://", "guess"),
        ("Copilot", "ms-copilot://", "guess"),
        ("DeepSeek", "deepseek://", "guess"),
        ("Meta AI", "metaai://", "guess"),
        ("Character.AI", "characterai://", "guess"),
        ("Replika", "replika://", "guess"),
    ]),
    ("News & reading", [
        ("Apple News", "applenews://", "ship"),
        ("Substack", "substack://", "ship"),
        ("Medium", "medium://", "ship"),
        ("Pocket", "pocket://", "high"),
        ("Apple Books", "ibooks://", "high"),
        ("NYT", "nytimes://", "med"),
        ("BBC News", "bbcnews://", "med"),
        ("Flipboard", "flipboard://", "med"),
        ("Feedly", "feedly://", "med"),
        ("Kindle", "kindle://", "med"),
        ("Wikipedia", "wikipedia://", "med"),
        ("Washington Post", "washingtonpost://", "guess"),
        ("The Guardian", "guardian://", "guess"),
        ("Libby", "libby://", "guess"),
        ("Google News", "googlenews://", "guess"),
        ("CNN", "cnn://", "guess"),
        ("Reuters", "reuters://", "guess"),
        ("AP News", "apnews://", "guess"),
        ("Bloomberg", "bloomberg://", "guess"),
        ("WSJ", "wsj://", "guess"),
        ("Financial Times", "ft://", "guess"),
        ("NPR", "npr://", "guess"),
        ("Al Jazeera", "aljazeera://", "guess"),
        ("Sky News", "skynews://", "guess"),
        ("Ground News", "groundnews://", "guess"),
        ("SmartNews", "smartnews://", "guess"),
        ("News Break", "newsbreak://", "guess"),
        ("Fox News", "foxnews://", "guess"),
        ("Newsmax", "newsmax://", "guess"),
        ("MSNBC", "msnbc://", "guess"),
        ("Politico", "politico://", "guess"),
        ("The Hill", "thehill://", "guess"),
    ]),
    ("Games", [
        ("Clash of Clans", "clashofclans://", "high"),
        ("Words with Friends", "WordsWithFriends3://", "high"),
        ("Roblox", "roblox://", "med"),
        ("Minecraft", "minecraft://", "med"),
        ("Candy Crush Saga", "candycrushsaga://", "guess"),
        ("Royal Match", "royalmatch://", "guess"),
        ("Monopoly Go", "monopolygo://", "guess"),
        ("Coin Master", "coinmaster://", "guess"),
        ("Gardenscapes", "gardenscapes://", "guess"),
        ("Homescapes", "homescapes://", "guess"),
        ("Toon Blast", "toonblast://", "guess"),
        ("Township", "township://", "guess"),
        ("Hay Day", "hayday://", "guess"),
        ("Clash Royale", "clashroyale://", "guess"),
        ("Brawl Stars", "brawlstars://", "guess"),
        ("Pokémon GO", "pokemongo://", "guess"),
        ("Genshin Impact", "genshinimpact://", "guess"),
        ("Honkai Star Rail", "honkaistarrail://", "guess"),
        ("Marvel Snap", "marvelsnap://", "guess"),
        ("Dice Dreams", "dicedreams://", "guess"),
        ("Solitaire Grand Harvest", "solitairegrandharvest://", "guess"),
        ("Bingo Blitz", "bingoblitz://", "guess"),
        ("8 Ball Pool", "eightballpool://", "guess"),
        ("Chess.com", "chesscom://", "guess"),
        ("NYT Games", "nytxwd://", "guess"),
        ("Subway Surfers", "subwaysurfers://", "guess"),
        ("Fortnite", "fortnite://", "guess"),
        ("Call of Duty Mobile", "codmobile://", "guess"),
        ("PUBG Mobile", "pubgmobile://", "guess"),
        ("Free Fire", "freefire://", "guess"),
        ("Among Us", "amongus://", "guess"),
    ]),
    ("Shopping", [
        ("Amazon", "com.amazon.mobile.shopping://", "ship"),
        ("eBay", "ebay://", "ship"),
        ("Temu", "temu://", "ship"),
        ("Shein", "shein://", "ship"),
        ("Walmart", "walmart://", "high"),
        ("Etsy", "etsy://", "med"),
        ("Target", "target://", "med"),
        ("AliExpress", "aliexpress://", "med"),
        ("Poshmark", "poshmark://", "guess"),
        ("Depop", "depop://", "guess"),
        ("Vinted", "vinted://", "guess"),
        ("Mercari", "mercari://", "guess"),
        ("StockX", "stockx://", "guess"),
        ("ASOS", "asos://", "guess"),
        ("Zara", "zara://", "guess"),
        ("H&M", "hm://", "guess"),
        ("Best Buy", "bestbuy://", "guess"),
        ("Costco", "costco://", "guess"),
        ("Wayfair", "wayfair://", "guess"),
        ("Sephora", "sephora://", "guess"),
    ]),
    ("Finance & trading", [
        ("Venmo", "venmo://", "high"),
        ("PayPal", "paypal://", "high"),
        ("Cash App", "squarecash://", "high"),
        ("Coinbase", "com.coinbase.consumer://", "high"),
        ("Robinhood", "robinhood://", "med"),
        ("Revolut", "revolut://", "med"),
        ("Binance", "binance://", "guess"),
        ("Crypto.com", "cryptocom://", "guess"),
        ("Webull", "webull://", "guess"),
        ("E*TRADE", "etrade://", "guess"),
        ("Fidelity", "fidelity://", "guess"),
        ("Monzo", "monzo://", "guess"),
    ]),
    ("Sports", [
        ("ESPN", "sportscenter://", "high"),
        ("NBA", "nba://", "guess"),
        ("NFL", "nfl://", "guess"),
        ("The Athletic", "theathletic://", "guess"),
        ("Bleacher Report", "bleacherreport://", "guess"),
        ("Sofascore", "sofascore://", "guess"),
        ("FotMob", "fotmob://", "guess"),
        ("theScore", "thescore://", "guess"),
    ]),
    # Last on purpose: sportsbooks are region- and age-gated, several demand
    # location permission at first launch, and some will not install outside a
    # licensed state. Expect a cluster of SKIPPED here and do not read it as
    # the schemes being wrong.
    ("Gambling & prediction", [
        ("DraftKings", "draftkings://", "med"),
        ("FanDuel", "fanduel://", "guess"),
        ("bet365", "bet365://", "guess"),
        ("Stake", "stake://", "guess"),
        ("BetMGM", "betmgm://", "guess"),
        ("Caesars", "caesars://", "guess"),
        ("ESPN Bet", "espnbet://", "guess"),
        ("Fanatics", "fanatics://", "guess"),
        ("PrizePicks", "prizepicks://", "guess"),
        ("Underdog", "underdog://", "guess"),
        ("Sleeper", "sleeper://", "guess"),
        ("Polymarket", "polymarket://", "guess"),
        ("Kalshi", "kalshi://", "guess"),
    ]),
    ("Dating", [
        ("Tinder", "tinder://", "ship"),
        ("Hinge", "hinge://", "ship"),
        ("Bumble", "bumble://", "ship"),
        ("Grindr", "grindr://", "med"),
        ("OkCupid", "okcupid://", "med"),
        ("Match", "match://", "guess"),
        ("Feeld", "feeld://", "guess"),
        ("Raya", "raya://", "guess"),
        ("Coffee Meets Bagel", "coffeemeetsbagel://", "guess"),
        ("Happn", "happn://", "guess"),
        ("Scruff", "scruff://", "guess"),
    ]),
    ("Habit & streak", [
        ("Duolingo", "duolingo://", "high"),
        ("Strava", "strava://", "high"),
        ("MyFitnessPal", "mfp://", "med"),
        ("Apple Fitness", "fitnessapp://", "guess"),
        ("Finch", "finch://", "guess"),
    ]),
    ("Food delivery", [
        ("DoorDash", "doordash://", "high"),
        ("Uber Eats", "ubereats://", "med"),
        ("Deliveroo", "deliveroo://", "med"),
        ("Instacart", "instacart://", "guess"),
        ("Just Eat", "justeat://", "guess"),
        ("Grubhub", "grubhub://", "guess"),
        ("Postmates", "postmates://", "guess"),
        ("Seamless", "seamless://", "guess"),
        ("Wolt", "wolt://", "guess"),
        ("Zomato", "zomato://", "guess"),
        ("Swiggy", "swiggy://", "guess"),
        ("Starbucks", "starbucks://", "guess"),
    ]),
    ("Browsing & lurking", [
        ("Zillow", "zillow://", "med"),
        ("Redfin", "redfin://", "med"),
        ("Rightmove", "rightmove://", "guess"),
        ("Autotrader", "autotrader://", "guess"),
    ]),
]

PAGE = """<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Scheme testbed</title>
<style>
  :root {{
    --paper:#FBFAF7; --card:#FFF; --ink:#1D1D1F; --chip:#ECE5D8;
    --secondary:rgba(60,60,67,.55); --tertiary:rgba(60,60,67,.45);
    --rule:rgba(60,60,67,.12);
    --ok:#2D6A4F; --bad:#9B2226; --skip:#6C6A66;
  }}
  @media (prefers-color-scheme: dark) {{
    :root {{
      --paper:#171614; --card:#211F1C; --ink:#F4F1EA; --chip:#ECE5D8;
      --secondary:rgba(235,230,218,.55); --tertiary:rgba(235,230,218,.40);
      --rule:rgba(235,230,218,.10);
      --ok:#74C69D; --bad:#E5989B; --skip:#9A968F;
    }}
  }}
  * {{ box-sizing:border-box; -webkit-tap-highlight-color:transparent; }}
  body {{ margin:0; background:var(--paper); color:var(--ink);
    font:17px/1.4 -apple-system,BlinkMacSystemFont,system-ui,sans-serif;
    padding:16px 16px calc(96px + env(safe-area-inset-bottom)); }}
  h1 {{ font-size:26px; letter-spacing:-.4px; margin:8px 0 2px; }}
  .lede {{ color:var(--secondary); font-size:15px; margin:0 0 20px; }}
  h2 {{ font-size:15px; font-weight:600; color:var(--secondary);
    margin:26px 0 8px; }}
  .card {{ background:var(--card); border-radius:20px; overflow:hidden; }}
  .row {{ display:flex; align-items:center; gap:12px; padding:12px 14px;
    min-height:60px; border-bottom:1px solid var(--rule); }}
  .row:last-child {{ border-bottom:0; }}
  .go {{ flex:1; text-decoration:none; color:inherit; display:block; }}
  .name {{ font-weight:500; }}
  .scheme {{ font:12px/1.3 ui-monospace,Menlo,monospace; color:var(--tertiary);
    word-break:break-all; }}
  .tier {{ font-size:10px; text-transform:uppercase; letter-spacing:.6px;
    color:var(--tertiary); }}
  .tier.guess {{ color:var(--bad); opacity:.75; }}
  .state {{ font-size:22px; width:38px; height:38px; line-height:38px;
    text-align:center; border-radius:10px; background:rgba(127,127,127,.08); }}
  .skip {{ border:1px solid var(--rule); background:transparent; color:var(--secondary);
    border-radius:999px; padding:7px 11px; font-size:12px; }}
  .bar {{ position:fixed; left:0; right:0; bottom:0; background:var(--card);
    border-top:1px solid var(--rule); padding:12px 16px calc(12px + env(safe-area-inset-bottom));
    display:flex; gap:10px; align-items:center; }}
  .count {{ flex:1; font-size:13px; color:var(--secondary); }}
  button.primary {{ background:var(--ink); color:var(--paper); border:0;
    border-radius:999px; padding:12px 18px; font-size:15px; font-weight:600; }}
  button.ghost {{ background:transparent; border:0; color:var(--secondary); font-size:14px; }}
</style></head><body>

<h1>Scheme testbed</h1>
<p class="lede">Tap a row to open it. Not installed? Hit <b>skip</b> — a tap
proves nothing without the app. Scoring is a guess: <b>tap the mark on the
right to correct any row</b> (cycles ✅ ❌ — blank).</p>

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
const KEY = 'scheme-testbed-v1';
let results = JSON.parse(localStorage.getItem(KEY) || '{{}}');
let pending = null, pendingAt = 0, timer = null;
const LAUNCH_WINDOW = 8000;   // a tap can only explain a backgrounding this soon after it

function mark(name, state) {{
  results[name] = state;
  localStorage.setItem(KEY, JSON.stringify(results));
  render();
}}

// A scheme that works backgrounds Safari, so the page goes hidden. That is the
// only trustworthy signal; the timer below is just a guess that nothing
// happened.
//
// The catch iOS adds: tapping a scheme raises a native "Open in <App>?"
// confirmation FIRST, and the page stays *visible* the whole time it is up. So
// the timeout will often fire while the user is still looking at the dialog.
// It therefore marks FAILED **provisionally and keeps `pending` set**, so if
// the user then confirms and the app launches, visibilitychange still upgrades
// the row to OPENED. Nulling `pending` here was the bug: a correct scheme
// scored as a failure and could never recover.
//
// `pending` must also be *bounded*, which the first fix missed: a failed row
// kept it set forever, so the next time Safari was backgrounded for any
// unrelated reason — switching apps, locking the phone, coming back to the
// page later — that stale row was upgraded to OPENED. Hence two guards: only
// a backgrounding within LAUNCH_WINDOW of the tap can count, and `pending`
// clears on BOTH visibility transitions, since a completed round trip cannot
// explain a later one.
document.addEventListener('visibilitychange', () => {{
  if (document.hidden && pending && Date.now() - pendingAt < LAUNCH_WINDOW) {{
    clearTimeout(timer);
    mark(pending, 'OPENED');
  }}
  pending = null;
}});

function tap(name) {{
  pending = name;
  pendingAt = Date.now();
  clearTimeout(timer);
  timer = setTimeout(() => {{ if (pending === name) mark(name, 'FAILED'); }}, 2500);
}}

// The manual override, and the reason the auto-detect never has to be perfect:
// tap a row's state cell to cycle it. Any row can be corrected by hand.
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
    cell.textContent = s === 'OPENED' ? '✅' : s === 'FAILED' ? '❌' : s === 'SKIPPED' ? '—' : '';
    cell.style.color = s === 'OPENED' ? 'var(--ok)' : s === 'FAILED' ? 'var(--bad)' : 'var(--skip)';
    if (s) done++;
  }});
  const total = document.querySelectorAll('[data-app]').length;
  document.getElementById('count').textContent = done + ' / ' + total + ' checked';
}}

// Copying is three attempts deep on purpose. `navigator.clipboard` does not
// exist outside a secure context, and this page is served over plain HTTP on
// the LAN — so on the phone the property is UNDEFINED and calling it throws a
// TypeError synchronously, before any promise exists for a .catch to catch.
// That is a button that does nothing at all, which is how this was found.
function copyOut() {{
  const lines = [];
  document.querySelectorAll('[data-app]').forEach(el => {{
    const n = el.dataset.app;
    lines.push(n + ': ' + (results[n] || 'UNTESTED'));
  }});
  const text = lines.join('\\n');
  const done = () => alert('Copied ' + lines.length + ' results. Paste them back.');

  // 1. The modern API, when the page happens to be served securely.
  if (navigator.clipboard && window.isSecureContext) {{
    navigator.clipboard.writeText(text).then(done).catch(() => reveal(text));
    return;
  }}
  // 2. The legacy path, which works over HTTP inside a user gesture.
  try {{
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', '');
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    ta.setSelectionRange(0, text.length);   // iOS ignores select() alone
    const ok = document.execCommand('copy');
    document.body.removeChild(ta);
    if (ok) {{ done(); return; }}
  }} catch (e) {{ /* fall through */ }}
  // 3. Always-works escape hatch: show it, pre-selected, and let the user copy.
  reveal(text);
}}

/// The fallback that cannot fail: the text on screen, selected, with the
/// keyboard suppressed so the selection survives the tap.
function reveal(text) {{
  document.getElementById('out').style.display = 'block';
  const box = document.getElementById('outbox');
  box.value = text;
  box.focus();
  box.setSelectionRange(0, text.length);
  box.scrollIntoView({{ block: 'center' }});
}}

function reset() {{
  if (confirm('Clear all results?')) {{ results = {{}}; localStorage.removeItem(KEY); render(); }}
}}

render();
</script>
</body></html>
"""


def build() -> str:
    """Render the page. Rows are plain anchors so iOS handles the scheme itself."""
    out = []
    for category, apps in CATALOG:
        out.append(f"<h2>{category} &middot; {len(apps)}</h2>\n<div class='card'>")
        for name, scheme, tier in apps:
            label = {"ship": "shipping", "high": "confirmed",
                     "med": "plausible", "guess": "guess"}[tier]
            cls = " guess" if tier == "guess" else ""
            out.append(
                f"<div class='row' data-app=\"{name}\">"
                f"<a class='go' href='{scheme}' onclick=\"tap('{name}')\">"
                f"<div class='name'>{name}</div>"
                f"<div class='scheme'>{scheme}</div>"
                f"<div class='tier{cls}'>{label}</div></a>"
                f"<button class='skip' onclick=\"mark('{name}','SKIPPED')\">skip</button>"
                f"<div class='state' onclick=\"cycle('{name}',event)\"></div></div>"
            )
        out.append("</div>")
    return PAGE.format(body="\n".join(out))


if __name__ == "__main__":
    print(build())

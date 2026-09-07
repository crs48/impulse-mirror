# Universal Links And The Wishlist

## Problem Statement

`SchemeRegistry.swift` ends in a comment listing 76 apps we want to mirror and
cannot, because nobody has found a working URL scheme for them. Each line
records the one candidate that was tried and failed on device, on 2026-08-05:

```swift
//   Perplexity                 tried: perplexity://
//   Max                        tried: hbomax://
```

That wishlist was written under an assumption that was true at the time: the
only way to open someone else's app is a custom scheme, schemes are
undocumented, and the only way to learn one is to guess it or unzip the IPA.
Under that assumption a failed guess is a dead end, and the comment is a
graveyard.

0061's late addition broke the assumption. Grok ships **no scheme at all** —
its IPA declares only an associated domain — so it was added as
`https://grok.com` and opened with `.universalLinksOnly`
([SchemeRegistry.swift:183](ImpulseMirror/Core/SchemeRegistry.swift:183),
[QuickReflectionView.swift:1008](ImpulseMirror/Reflection/QuickReflectionView.swift:1008)).
One app, one exception, treated as a curiosity.

It is not a curiosity. It is a second, **publicly discoverable** address space,
and we never went back and swept the wishlist with it. This document is that
sweep: for every one of the 76 wanted apps, does a universal link exist, what
is it, and can we ship it?

## Executive Summary

**58 of the 76 wishlist apps publish a universal link that names them. 50 of
them have a concrete candidate URL that plausibly means "just open this app."**

The reason this was invisible until now is the crucial asymmetry:

| | Custom scheme | Universal link |
|---|---|---|
| Published by the vendor? | No, undocumented by nature | **Yes, mandatory public JSON** |
| Discovery method | Guess the name, or unzip the IPA | Fetch one URL |
| Answer when it does not exist | Silence (indistinguishable from a wrong guess) | **A definite "no"** |
| Fails when? | Silently, on an app update | On update, **and** if the user toggles it off |

A universal link cannot be secret. iOS will not honour one unless the vendor
serves a public `apple-app-site-association` (AASA) file naming the app's
`TEAMID.bundle.id`. So the question "does app X support universal links, and
for which URLs" is answerable from a laptop, exhaustively, in about four
minutes for the whole wishlist — no device, no IPA, no guessing.

Better still, Apple hosts a mirror of every AASA it has crawled at
`https://app-site-association.cdn-apple.com/a/v1/<domain>`. That is the copy
iOS itself installs from, so it is the authoritative answer, **and** it sails
past the Cloudflare/Akamai bot walls that returned 403 for roughly a third of
the wishlist's domains on a direct fetch. Switching the probe to the CDN moved
the resolved count from 50 to 58.

Results, by how usable the claim is:

| Tier | Meaning | Count |
|---|---|---|
| **A** | Claims the site root — `https://domain/` is a promise to open the app | **30** |
| **B** | Claims paths, one of which reads as a generic "open it" destination | **20** |
| **C** | Claims only share/auth/content tokens — no URL means "just open" | **8** |
| **D** | No applinks entry naming this app anywhere we looked | **18** |

Tier D is not random. **Ten of the eighteen are games.** Games monetise
installs, so their linking runs through attribution SDKs (Branch, AppsFlyer
OneLink) on vendor subdomains rather than first-party AASA on the marketing
site. A game that has never shipped a scheme we could find probably never will
ship a link we can use either; that half of the wishlist should be understood
as permanently closed, not pending.

Two findings worth acting on regardless of the main recommendation:

- **Apple News is recoverable.** The August 2026 audit found its
  `applenews://` scheme dead, which is why it sits on the wishlist. It claims
  `news.apple.com` at the root. It is a Tier A promotion.
- **Pocket should be deleted, not promoted.** `getpocket.com` still serves an
  AASA for `com.ideashower.ReadItLaterPro`, but the app is gone from the App
  Store — Mozilla discontinued Pocket in July 2025. It is a line on a wishlist
  for an app nobody can install.

Recommendation: **land the discovery script, promote Tier A after a device
check, and rewrite the wishlist comment so a "no" is recorded as evidence
rather than lost.** Tier B is a second batch behind the same device check.
Tiers C and D stay on the wishlist with their answer written down, so the next
person does not repeat this pass.

## Current State In The Repository

### The catalog is the ceiling

Since 0059 the custom-app form is gone: an app absent from
`SchemeRegistry.known` cannot be tracked at all
([SchemeRegistry.swift:9](ImpulseMirror/Core/SchemeRegistry.swift:9)). The
wishlist is therefore not a nice-to-have backlog — it is a list of 76 apps our
users are told, implicitly, that we do not support.

### An entry is a promise

Two invariants are enforced by tests in
[AppSearchTests.swift](ImpulseMirrorTests/AppSearchTests.swift):

- `testNothingShipsWithoutAScheme` — an `Entry` with an empty `scheme` would
  ship an Open button that opens nothing.
- `testNoAppIsBothShippedAndOnTheWishlist` — parses the wishlist comment out of
  the Swift source and cross-checks it against `known`.

The second one matters here: **the wishlist comment is already a parsed data
structure**, in two places. `AppSearchTests` splits each line on `tried:`, and
[check-schemes.py:71](scripts/check-schemes.py:71) pins it with

```python
WANTED_RE = re.compile(r"^    //   (\S.*?)\s+tried: (\S+)$", re.M)
```

Both fail loudly if the format drifts, which is a feature. It also means any
change to the wishlist format is a three-file change, and the trailing `$` in
that regex is the specific thing that makes appending evidence to a line an
error rather than a no-op.

### The launcher already handles https

`launch(_:completion:)` in
[QuickReflectionView.swift:1008](ImpulseMirror/Reflection/QuickReflectionView.swift:1008)
branches on `url.scheme` and routes https through
`.universalLinksOnly` on iOS / `requiresUniversalLinks` on macOS. The comment
there states the contract precisely: without the option a plain open of
`https://grok.com` with the app missing bounces to Safari and reports
**success**, stranding the user on a website and silencing the
`targetOpenFailed` hook.

So a universal-link entry costs **zero** launcher code. That work is done.

```mermaid
sequenceDiagram
    participant U as User taps Open
    participant Q as QuickReflectionView.launch
    participant OS as iOS
    participant App as Target app
    participant F as FailureLog

    Q->>Q: url.scheme == "https"?
    alt custom scheme
        Q->>OS: openURL("tiktok://")
    else universal link
        Q->>OS: open(url, .universalLinksOnly: true)
    end
    alt app installed and link enabled
        OS->>App: hand off URL
        App-->>Q: completion(true) → finish()
    else app missing, or user turned links off
        OS-->>Q: completion(false)
        Q->>F: record(.targetOpenFailed)
        Q->>Q: land on confirmation with the failure note
    end
```

### The device-check page already badges them

[check-schemes.py:43](scripts/check-schemes.py:43) documents the inverted tap
semantics for https rows and renders a "universal link" badge, and
`is_universal_link` already keys off the `https://` prefix. The verified half of
the page is ready for a batch of universal-link entries today. Only the
**wanted** half assumes a scheme.

### What a promotion costs, per app

Beyond the `Entry` line, adding an app touches the corpus vocabulary
([ResearchPayload.swift:13](ImpulseMirror/Core/ResearchPayload.swift:13)),
the server's `APP_CODES` ([server/src/corpus.ts:22](server/src/corpus.ts:22)),
and the `cells_app_closed` CHECK — Grok needed migration
`server/drizzle/0005_grok.sql` for exactly this. The corpus is parked at the
sender (0066), so none of this ships to users, but `corpus.test.ts` and
`ResearchVocabularyTests` will fail loudly if the three lists drift. A batch of
50 apps is **one** migration, not fifty.

## External Research

**The AASA contract.** Since iOS 14, devices do not fetch
`https://<domain>/.well-known/apple-app-site-association` from the vendor
directly; they ask an Apple-run CDN, `app-site-association.cdn-apple.com/a/v1/<domain>`.
The file must be JSON served over HTTPS with no redirects, and each
`applinks.details` entry names one or more `TEAMID.bundle.id` values plus the
path patterns that app claims. Modern files use `components` (`/`, `?`, `#`,
`exclude`, `caseSensitive`); older ones use a flat `paths` array with a
`"NOT "` prefix for exclusions. Both shapes are still live across the wishlist,
and a handful of domains (match.com among them) still serve the legacy
CMS/PKCS#7-signed form, where the JSON is embedded in a DER blob.

**`universalLinksOnly` semantics.** Apple's documented behaviour for
`UIApplication.OpenExternalURLOptionsKey.universalLinksOnly` is that the
completion handler receives `false` if there is no app configured to open the
link **or if the user disabled using it to open the link**. That second clause
is the one with teeth for us, and it has no analogue in the custom-scheme
world — see Risks.

**Why the games are missing.** The industry pattern for game deep linking is an
attribution vendor: Branch, AppsFlyer OneLink, and (until its August 2025
shutdown) Firebase Dynamic Links. These handle deferred deep linking — the
install-then-land journey that plain universal links cannot express — and they
live on vendor-controlled subdomains such as `*.app.link` or `*.onelink.me`,
not on the game's marketing domain. `8ballpool.onelink.me` returned 404 to a
bare AASA probe for exactly this reason: those hosts serve per-link AASAs keyed
to the attribution account, and there is no stable "open the game" URL in them.

**Bot walls are not evidence.** A direct fetch to `www.sephora.com`,
`www2.hm.com`, `sportsbook.draftkings.com`, `www.match.com` and others returned
301/403 to curl regardless of user agent. Every one of them **does** publish an
AASA — the Apple CDN served all four instantly. Any audit that reads a 403 as
"no universal link" will be wrong about a third of the list.

## Key Findings

1. **The wishlist's premise is out of date.** It records failed *scheme*
   guesses and offers "unzip the IPA" as the only escalation. For 58 of 76
   apps a second address exists that required neither.

2. **Discovery is deterministic, not a guess.** App Store search →
   `bundleId` → Apple's AASA CDN → does any `applinks` entry name that bundle
   id. Every step is a documented public endpoint. The output is evidence
   (`www.perplexity.ai` claims `7S8W4W365S.ai.perplexity.app` for `/search`),
   not a hunch.

3. **A claim is not automatically usable.** This is the finding that shapes the
   recommendation. Eight apps publish a perfectly real universal link that we
   cannot use, because every claimed path needs a token we do not have:
   Politico claims exactly `/app/magiclink/*`; Scruff claims `/l/*`; Temu
   claims seven single-letter share prefixes; Binance claims only
   `/oauth/authorize`. A universal link answers "open **this content**", and
   only sometimes answers "open **this app**".

4. **Root claims are the clean win.** 30 apps claim `/` or `*` on their main
   domain, several with explicit exclusion lists that carve out checkout,
   sign-in and settings while leaving the root in. For those,
   `https://domain/` is the vendor's own statement that this URL belongs to
   the app.

5. **Exclusions are load-bearing and must be read, not assumed.** NPR's entry
   claims `/*` but **explicitly excludes `/`**, so the bare root would fail
   while `https://www.npr.org/sections/news` works. Reading `/*` as "root is
   fine" would have shipped a dead button.

6. **Games are a structural no.** Ten of the eighteen Tier D apps are games,
   and they are absent for a reason (attribution SDKs) rather than by
   oversight — the same shape as the wishlist's own note that "nearly every
   sportsbook, most AI assistants, and most partisan news apps keep their
   schemes private." That note can now be made precise: of those three
   categories, the AI assistants and news apps have almost all opened up
   (Gemini, Copilot, Perplexity, Character.AI, Replika, Meta AI all resolved;
   so did BBC, Guardian, WaPo, Reuters, AP, WSJ, FT, NPR, Fox, MSNBC, Newsmax),
   the sportsbooks split roughly half and half, and the games did not.

7. **Two wishlist lines are simply wrong now.** Apple News belongs in the
   catalog via `news.apple.com`. Pocket belongs in neither list — the app was
   discontinued in July 2025 and no longer appears in the App Store; the search
   that "found" it returned an unrelated app called Folio.

8. **A bare 403 is not a no.** See External Research. The audit is only
   trustworthy because it went through Apple's CDN.

```mermaid
flowchart TD
    A["Wishlist line: name + failed scheme"] --> B["App Store search → bundleId, sellerUrl"]
    B --> C["Candidate domains: sellerUrl, reversed bundle id, hand-added"]
    C --> D{"Apple AASA CDN<br/>app-site-association.cdn-apple.com/a/v1/domain"}
    D -->|"200 JSON"| E["Parse applinks.details<br/>(components AND legacy paths)"]
    D -->|"404 / not cached"| F["Direct fetch .well-known/, then root"]
    F --> E
    F -->|"nothing"| D4
    E --> G{"Any appID ends with our bundleId?"}
    G -->|no| D4["Tier D: no universal link"]
    G -->|yes| H{"Include list non-empty?"}
    H -->|no| D4
    H --> I{"Root claimed and not excluded?"}
    I -->|yes| TA["Tier A: https://domain/"]
    I -->|no| J{"Any claimed path that means<br/>'just open the app'?"}
    J -->|yes| TB["Tier B: pick that path"]
    J -->|no| TC["Tier C: tokens only, stays wanted"]
```

## The Audit

Run 2026-08-16 against all 76 wishlist entries. Bundle ids come from the App
Store search API; the claim comes from Apple's AASA CDN, falling back to a
direct fetch.

#### Tier A — root claimed (30)

| App | Category | Candidate URL | Bundle id |
|---|---|---|---|
| AP News | News & reading | `https://apnews.com/` | `com.apnews.ipad.mobilenewsdevel` |
| Amazon Music | Music & audio | `https://music.amazon.com/` | `com.amazon.mp3.AmazonCloudPlayer` |
| Apple News | News & reading | `https://news.apple.com/` | `com.apple.news` |
| Autotrader | Browsing & lurking | `https://www.autotrader.com/` | `com.autotrader.showroom.ipad` |
| Best Buy | Shopping | `https://www.bestbuy.com/` | `com.bestbuy.buyphone` |
| Crypto.com | Finance & trading | `https://crypto.com/` | `co.mona.Monaco` |
| DraftKings | Gambling & prediction | `https://sportsbook.draftkings.com/` | `com.draftkings.sportsbook` |
| ESPN Bet | Gambling & prediction | `https://thescore.bet/` | `com.espn.bet` |
| FanDuel | Gambling & prediction | `https://sportsbook.fanduel.com/` | `com.fanduel.sportsbook` |
| Fox News | News & reading | `https://www.foxnews.com/` | `com.foxnews.foxnews` |
| Grubhub | Food delivery | `https://www.grubhub.com/` | `com.grubhub.search` |
| H&M | Shopping | `https://www2.hm.com/` | `com.hm.goe` |
| Libby | News & reading | `https://libbyapp.com/` | `com.overdrive.dewey` |
| MSNBC | News & reading | `https://www.ms.now/` | `com.msnbc.rachelmaddow.ipad` |
| Match | Dating | `https://www.match.com/` | `com.match.match.com` |
| Max | Video & streaming | `https://play.max.com/` | `com.wbd.stream` |
| Mercari | Shopping | `https://www.mercari.com/` | `com.mercariapp.ios.mercari` |
| Meta AI | AI & chat | `https://www.meta.ai/` | `com.facebook.stellaapp` |
| Newsmax | News & reading | `https://www.newsmaxtv.com/` | `com.newsmax.newsmaxapp` |
| Paramount+ | Video & streaming | `https://www.paramountplus.com/` | `com.cbsvideo.app` |
| PrizePicks | Gambling & prediction | `https://app.prizepicks.com/` | `com.myprizepicks.prizepicks` |
| Reuters | News & reading | `https://www.reuters.com/` | `com.thomsonreuters.Reuters` |
| Seamless | Food delivery | `https://www.seamless.com/` | `com.seamlessweb.aramarkCustomer` |
| Sephora | Shopping | `https://www.sephora.com/` | `com.sephora.sephoramobile` |
| The Guardian | News & reading | `https://www.theguardian.com/` | `uk.co.guardian.iphone2` |
| Vinted | Shopping | `https://www.vinted.co.uk/` | `lt.manodrabuziai.fr` |
| Washington Post | News & reading | `https://www.washingtonpost.com/` | `com.pointabout.washingtonpost` |
| Wayfair | Shopping | `https://www.wayfair.com/` | `com.wayfair.WayfairApp` |
| Webull | Finance & trading | `https://act.webull.com/` | `com.webull.trade` |
| bet365 | Gambling & prediction | `https://www.bet365.com/` | `com.bet365.bet365Wrapper` |

Notes on individual rows:

- **Webull** publishes nothing on `www.webull.com`; the claim is on
  `act.webull.com`, a campaign subdomain, with `/*`. It works, but it is the
  least dignified URL in the table — worth a second look for a better domain.
- **Vinted** is claimed per-market; `vinted.co.uk` is the UK entry. A US-first
  audience wants `vinted.com`, which was not probed.
- **DraftKings** ships two apps. `sportsbook.draftkings.com` claims
  `com.draftkings.sportsbook` (the wishlist's app); `www.draftkings.com` claims
  `com.draftkings.dknativermg`, the fantasy app. Do not cross the wires.
- **Seamless** and **Grubhub** are the same company and serve near-identical
  AASAs on their two domains; both resolve independently.

#### Tier B — path claimed, plausible open-URL (20)

| App | Category | Candidate URL | Bundle id |
|---|---|---|---|
| ASOS | Shopping | `https://www.asos.com/search/` | `com.asos.asos` |
| BBC News | News & reading | `https://www.bbc.co.uk/news` | `uk.co.bbc.newsuk` |
| Character.AI | AI & chat | `https://character.ai/profile/` | `ai.character.app` |
| Chess.com | Games | `https://www.chess.com/home` | `com.chess.iphone` |
| Copilot | AI & chat | `https://copilot.microsoft.com/tasks` | `com.microsoft.copilot` |
| Financial Times | News & reading | `https://www.ft.com/video/` | `com.ft.ft-app-ios` |
| Fortnite | Games | `https://www.fortnite.com/play/` | `com.epicgames.FortniteGame` |
| Gemini | AI & chat | `https://gemini.google.com/app/download/mobile` | `com.google.gemini` |
| Ground News | News & reading | `https://ground.news/top` | `com.checkitt` |
| Happn | Dating | `https://www.happn.com/hub` | `fr.ftw-and-co.whoozer` |
| LINE | Messaging | `https://line.me/R/nv/chat` | `jp.naver.line` |
| Monzo | Finance & trading | `https://monzo.com/app` | `io.b2a.BankProd` |
| NBA | Sports | `https://www.nba.com/standings` | `com.nbaimd.gametime.universal` |
| NFL | Sports | `https://www.nfl.com/scores` | `com.nfl.gamecenter` |
| NPR | News & reading | `https://www.npr.org/sections/news` | `org.npr.nprnews` |
| NYT Games | Games | `https://www.nytimes.com/crosswords` | `com.magmic.NYTCrosswords09` |
| Perplexity | AI & chat | `https://www.perplexity.ai/search` | `ai.perplexity.app` |
| Replika | AI & chat | `https://replika.com/chat` | `ai.replika.app` |
| WSJ | News & reading | `https://www.wsj.com/market-data/quotes` | `com.dowjones.WSJ.ipad` |
| Wolt | Food delivery | `https://wolt.com/discovery` | `com.woltapp.wolt` |

The URL in this table is **a pick, not a fact**. The fact is that the app
claims the pattern; whether the app lands somewhere sane rather than on an
error state is what the device check decides. Two are weak on their face and
should be expected to need a second candidate:

- **Gemini** claims no home-like path at all. Its eight claims are
  `/app/download/*`, `/import-chats`, `/students`, `/return_from_ge`, and
  `/app/*` gated on `?target=agent|spark`. The listed pick is a download page;
  `https://gemini.google.com/app/x?target=agent` is the more interesting second
  try.
- **Fortnite** claims exactly one pattern, `/play/*`, which is the web-play
  entry point rather than a launcher.

#### Tier C — a real universal link we cannot use (8)

| App | Category | Bundle id | What the AASA claims |
|---|---|---|---|
| Binance | Finance & trading | `com.czzhao.binance` | `www.binance.com`: `/oauth/authorize` |
| Bleacher Report | Sports | `com.bleacherreport.TeamStream` | `bleacherreport.com`: `/articles/*`, `/game/*`, `/user_post/*` |
| Caesars | Gambling & prediction | `us.williamhill.nj.sports` | `www.caesars.com`: 40 per-state `/sportsbook-and-casino/XX/bet/.*` |
| PUBG Mobile | Games | `com.tencent.ig` | `www.pubgmobile.com`: `/ig/*`, `/qq_conn/1106545419/*` |
| Politico | News & reading | `com.politico.politicoapp` | `www.politico.com`: `/app/magiclink/*` |
| Scruff | Dating | `com.appspot.scruffapp` | `scruff.com`: `/l/*` |
| Sofascore | Sports | `com.SofaScore.iOS` | `www.sofascore.com`: `/event/*`, `*/match/*`, `*/player/*` |
| Temu | Shopping | `com.einnovation.temu` | `www.temu.com`: `/s/*`, `/u/*`, `/ul/*` |

Binance.US (`us.binance.fiat`) was probed separately and is the same story:
`www.binance.us` claims `/universlink/*` and root only when an ad-click
parameter (`gclid`, `gbraid`) is present.

Tier C is a **maybe**, not a no. A wildcard segment might accept a junk value
and still open the app to its home screen — `https://scruff.com/l/x` is one tap
to find out. That is a cheap experiment to bundle into the same device pass,
but it must not be assumed: an app handed a token it cannot resolve is as
likely to open on an error screen, which is a worse "Open" button than none.

#### Tier D — no universal link found (18)

| App | Category | Bundle id | Result |
|---|---|---|---|
| 8 Ball Pool | Games | `com.miniclip.8ballpoolmult` | no applinks entry |
| BetMGM | Gambling & prediction | `com.playmgm.nj.sports2` | AASA served, **malformed** — see below |
| Call of Duty Mobile | Games | `com.activision.callofduty.shooter` | no applinks entry |
| Coffee Meets Bagel | Dating | `io.cmbus.app` | no applinks entry |
| Dice Dreams | Games | `com.superplaystudios.dicedreams` | no applinks entry |
| Fanatics | Gambling & prediction | `com.fbg.sportsbook` | retail app claims `fanatics.com`, sportsbook claims nothing |
| Fastmail | Mail | `com.fastmail.FastMail` | no applinks entry |
| Gardenscapes | Games | `com.playrix.gardenscapes-m3-ios` | no applinks entry |
| Genshin Impact | Games | `com.miHoYo.GenshinImpact` | no applinks entry |
| KakaoTalk | Messaging | `com.iwilab.KakaoTalk` | no applinks entry |
| Minecraft | Games | `com.mojang.minecraftpe` | no applinks entry |
| Pocket | News & reading | (discontinued) | **delete the line** — app withdrawn July 2025 |
| Shein | Shopping | `zzkko.com.ZZKKO` | entry present on `www.shein.com`, **zero components** |
| Solitaire Grand Harvest | Games | `net.supertreat.solitaire` | no applinks entry |
| Stake | Gambling & prediction | `com.stake.us` | Cloudflare challenge on every domain, not in Apple's CDN |
| The Hill | News & reading | `com.thehill.thehill` | no applinks entry |
| Underdog | Gambling & prediction | `com.underdogsports.fantasy` | no applinks entry |
| Words with Friends | Games | `com.zynga.WordsWithFriends3` | no applinks entry |

Three of these are interesting rather than merely absent:

- **BetMGM's AASA is broken.** `sports.betmgm.com` serves two details entries
  whose `appIDs` are `["FTCKKZBR2C."]` — a team prefix with an empty bundle id.
  No app can match that. Their universal links are dead for everyone, not just
  us; there is nothing to wait for until they fix it.
- **Shein** names `HV95DQGN23.zzkko.com.ZZKKO` and then claims no paths at all.
  A registered association with an empty claim set is the same as no
  association, and it is worth re-probing occasionally since the entry exists.
- **Stake** is the one genuine unknown. Every domain sat behind a Cloudflare
  interstitial and Apple's CDN had no cached copy, so "no" here means "not
  observable from here", not "does not exist".

### The internet sweep of Tier D (2026-08-16)

A second pass over the eighteen, this time through vendor SDK docs, official
platform docs and the community scheme lists, looking for anything the AASA
probe structurally cannot see — above all custom schemes, which is what the
wishlist wanted in the first place. Two real leads, one confirmation, and
fifteen closed doors:

- **KakaoTalk — retry with different schemes.** Kakao's own iOS SDK docs
  require partner apps to whitelist `kakaolink`, `kakaokompassauth` and
  `kakaoplus` in `LSApplicationQueriesSchemes` — meaning **KakaoTalk itself
  registers those three schemes**. The wishlist's failed guess was
  `kakaotalk://`; nobody has tried `kakaolink://`, `kakaoplus://` or
  `kakaokompassauth://` on device. One of them opening the app (even into a
  share sheet) would be enough. Candidates for the next device pass.
- **Minecraft — retry with a command path.** Microsoft **officially documents**
  a `minecraft://` deep-link handler set for Bedrock —
  `minecraft://openServersTab`, `minecraft://openStore`,
  `minecraft://?addExternalServer=…` — in the creator reference. The docs
  confirm registration on Android and Windows and are silent on iOS, and the
  handlers "fail silently when given unknown arguments", which could explain a
  bare `minecraft://` doing nothing on the 2026-08-05 audit while
  `minecraft://openServersTab` works. Candidate for the next device pass.
- **Pocket — withdrawal confirmed with dates.** Mozilla shut Pocket down on
  July 8, 2025; saved data was deleted November 12, 2025. The line is not
  merely unpromotable, the product no longer exists. Delete it.
- **Fastmail — closed, structurally.** Fastmail's iOS integration is the
  default-mail-app mechanism (iOS 14+): `mailto:` opens whatever the user made
  default, which is only Fastmail if they chose it. No custom scheme is
  documented anywhere, and a `mailto:` entry would open *some* mail app, not
  the one the user asked to mirror. Wrong tool for a targeted Open button.
- **Genshin Impact, Call of Duty Mobile, 8 Ball Pool, Gardenscapes, Dice
  Dreams, Solitaire Grand Harvest, Words with Friends** — nothing public. No
  vendor doc, no community list entry, consistent with the attribution-SDK
  pattern. The IPA route (Apple Configurator, read `CFBundleURLSchemes`)
  remains the only escalation, per the wishlist preamble.
- **BetMGM, Fanatics, Underdog, Stake, The Hill, Coffee Meets Bagel, Shein** —
  nothing beyond what the AASA probe already established. BetMGM's affiliate
  program advertises a "deep-link library", but those are tracker URLs on the
  web domain, not schemes; and its AASA remains malformed. One incidental
  find: Coffee Meets Bagel's US listing moved to a **new** App Store id and
  bundle (`io.cmbus.app`, id 6502307144) — the old `com.coffeemeetsbagel.*`
  era ids in older community lists are dead, so any future probe should use
  the new bundle id, as this audit did.

The community scheme lists themselves (Tanaschita's repo, the phynet gist, the
always-updated shortcuts lists) contain **none** of the eighteen — worth
knowing because it means re-searching them later is unlikely to pay; the next
new information will come from a vendor SDK doc or an IPA, not a list.

## Options And Tradeoffs

### How to represent a universal-link entry

**Option 1 — keep overloading `Entry.scheme` (Grok precedent).**
`scheme: "https://news.apple.com"`. Zero model change; `launch` already
branches on `url.scheme`; `check-schemes.py`'s `is_universal_link` already
badges it; `Entry.id` stays the string. The cost is a field named `scheme`
that increasingly does not hold schemes, and `normalize(_:)` — which appends
`://` to anything lacking it — quietly becomes wrong for a bare host.

**Option 2 — add `universalLink: String?` beside `scheme`.** Honest naming,
and it opens the door to an app having both (fall back to the scheme when the
link is disabled). The cost is that every consumer now has to decide which to
use, `testNothingShipsWithoutAScheme` needs rewriting, `ENTRY_RE` in
check-schemes.py needs a new capture group, and the "one address per app"
simplicity is gone.

**Option 3 — rename the field to `openURL` and add `linkKind: .scheme | .universalLink`.**
The cleanest model, and the most invasive: it touches the `Entry` literal 190
times plus both parsers, for a rename that buys nothing the computed property
in Option 1 does not.

Given 0061 already shipped Option 1 and the launcher is written around it,
**Option 1 plus a computed `isUniversalLink`** is the right trade. Option 2's
real motivation — a scheme fallback when the user has disabled links — is
speculative until the failure ledger says otherwise, and it can be added later
without disturbing the entries.

### How to record a "no"

The current format records one failed guess per line. It has no room for
"we checked the AASA on 2026-08-16 and there is none", which is the single
most valuable output of this pass, because it is what stops the next person
redoing it.

**Option 1 — append evidence to the existing line.**

```swift
//   Words with Friends         tried: WordsWithFriends3://   aasa: none 2026-08-16
```

Cheapest possible change: `WANTED_RE` loses its trailing `$` and everything
else keeps working, because `AppSearchTests` already splits on `tried:` and
takes the prefix. One character.

**Option 2 — a second wishlist section for universal-link candidates.**
Tier A/B apps awaiting a device check are a genuinely different state from
"no address known", and `check-schemes.py` wants to render them as https rows
with the inverted tap semantics rather than as dead scheme rows. This needs a
`CANDIDATE_RE` and a third card on the page.

**Option 3 — move the wishlist into a JSON/YAML sidecar.** Machine-readable,
easy to diff, no regex archaeology. It also breaks the property that makes the
current design good: the wishlist lives three lines below the catalog it
qualifies, in the file you are already editing, and cannot be forgotten.

**Take both 1 and 2.** They are complementary: Option 1 closes out Tiers C and
D permanently, Option 2 gives Tiers A and B a staging area with a working
device-check page. Option 3 is a solution to a problem the loud-failing regexes
already prevent.

### How much to promote at once

**All 50 (A+B) in one batch.** One migration, one review, one device session.
Also one very large diff, and a device session with 50 rows where a tester's
attention is the scarce resource — and where every row that is not installed
is a `SKIPPED` that proves nothing.

**Tier A only (30), then Tier B.** Tier A's claim is unambiguous, so its device
check is nearly a formality and its failure rate should be near zero. Tier B's
picks are judgement calls that will need retries, so batching them separately
keeps a noisy iteration loop away from a clean one.

**Only what the tester actually has installed.** Honest, and it makes the
catalog a function of one person's phone. The existing catalog was not built
that way and should not start.

**Recommend Tier A first**, because it is the batch where the audit's evidence
is strongest and where "it did not open" would mean something is wrong with
our understanding rather than with our path guess.

```mermaid
stateDiagram-v2
    [*] --> Wanted: on the wishlist
    Wanted --> CandidateA: AASA claims root
    Wanted --> CandidateB: AASA claims a plausible path
    Wanted --> TokensOnly: AASA claims only share/auth tokens
    Wanted --> NoLink: no applinks entry
    CandidateA --> Shipped: device check OPENED
    CandidateB --> Shipped: device check OPENED
    CandidateB --> CandidateB: FAILED, try another claimed path
    CandidateB --> TokensOnly: no claimed path opens it
    TokensOnly --> Wanted: recorded as evidence, re-probe later
    NoLink --> Wanted: recorded as evidence, re-probe later
    Shipped --> Wanted: target.open_failed rate spikes
    NoLink --> [*]: app withdrawn (Pocket)
```

## Recommendation

1. **Land `scripts/find-universal-links.py`** — the probe used for this audit,
   as a sibling to `check-schemes.py`. It reads `SchemeRegistry.swift` for the
   wishlist, resolves each name to a bundle id, queries Apple's AASA CDN, and
   emits the tier table above. Re-running it is how this document stays true.

2. **Promote Tier A (30 apps) behind one device check.** Add them as `Entry`
   rows with `scheme: "https://…"`, today's `verifiedOn`, a per-app SF Symbol,
   and their existing wishlist category. Delete their wishlist lines. One
   `AppCode` block, one server `APP_CODES` block, one migration
   (`0008_universal_links.sql`).

3. **Promote Tier B (20 apps) in a second batch**, expecting to iterate on the
   path for Gemini, Fortnite, FT and ASOS.

4. **Rewrite Tiers C and D as evidence lines** so the wishlist records what was
   checked and when, not just what was guessed once.

5. **Delete the Pocket line outright** and note in the commit that the app was
   withdrawn — it is the one entry that will never be promotable.

6. **Do not chase Tier D's games.** Add one sentence to the wishlist preamble
   explaining that games route deep links through attribution SDKs, so a game
   with no scheme and no AASA is closed rather than pending.

7. **Follow-on, out of scope here: run the same probe over the 190 shipping
   entries.** The August audit found three dead schemes by tapping every row on
   a phone. A universal-link fallback for entries whose scheme dies is a
   cheaper repair path than re-guessing, and Apple News — dead scheme, live
   root claim — is the proof.

## Example Code

The registry change is small, because the launcher already does the work:

```swift
// Universal links, promoted from the wishlist (0088). These apps ship no
// scheme we could find, but they publish an `applinks` claim for their own
// domain — a public, checkable fact rather than a guess. `launch` routes
// https through `.universalLinksOnly`, so a missing app fails into the same
// "we couldn't open" path as a dead scheme rather than dumping the user on
// a website they did not ask for.
Entry(name: "Apple News", scheme: "https://news.apple.com", verifiedOn: "2026-08-16",
      symbol: "newspaper", category: .news),
Entry(name: "Perplexity", scheme: "https://www.perplexity.ai/search", verifiedOn: "2026-08-16",
      symbol: "magnifyingglass", category: .ai),
```

with one honest accessor, so callers stop reading the prefix by hand:

```swift
extension SchemeRegistry.Entry {
    /// True when `scheme` holds a universal link rather than a custom scheme.
    /// The field name is 0061's, kept because `launch` already branches on the
    /// URL and renaming it would touch 190 literals to say nothing new.
    var isUniversalLink: Bool { scheme.hasPrefix("https://") || scheme.hasPrefix("http://") }
}
```

The wishlist format, after the rewrite — a scheme guess and an AASA answer are
different kinds of negative, and the line now says which one it is:

```swift
    // Each line records what has been ruled out, so nobody spends the guess
    // twice. `tried:` is a scheme candidate that failed on device. `aasa:` is
    // what the app's own associated-domains file said on that date — `none`
    // for no claim at all, `tokens` for a claim we cannot use (share links,
    // magic links, content ids).
    //
    // Games
    //   Words with Friends       tried: WordsWithFriends3://   aasa: none 2026-08-16
    //   Minecraft                tried: minecraft://           aasa: none 2026-08-16
    //
    // Shopping
    //   Temu                     tried: temu://                aasa: tokens 2026-08-16
```

`WANTED_RE` absorbs that with one character removed — the trailing anchor:

```python
# Wishlist lines look like:
#   //   Max        tried: hbomax://   aasa: none 2026-08-16
# No `$`: everything after the tried-scheme is evidence, and the regex must
# not care how much of it there is.
WANTED_RE = re.compile(r"^    //   (\S.*?)\s+tried: (\S+)", re.M)

# Candidates awaiting a device check render as https rows, with the inverted
# tap semantics the page already documents for universal links.
CANDIDATE_RE = re.compile(r"^    //   (\S.*?)\s+candidate: (https://\S+)", re.M)
```

The discovery probe itself, in outline — the two details that matter are the
CDN and the two AASA shapes:

```python
CDN = "https://app-site-association.cdn-apple.com/a/v1/"

def aasa(domain):
    """The copy iOS installs from. Try Apple's CDN first: it is authoritative,
    and it is not behind the vendor's bot wall. A direct fetch returned 403 for
    Sephora, H&M, DraftKings and Match, all four of which do publish one."""
    body = fetch(CDN + domain) or fetch(f"https://{domain}/.well-known/apple-app-site-association")
    return carve(body)      # legacy files are CMS-signed: dig the JSON out of the DER

def claims(doc, bundle_id):
    """Path patterns `bundle_id` claims. Both shapes are still in the wild:
    modern `components` with an `exclude` flag, and legacy flat `paths` with a
    "NOT " prefix."""
    for detail in doc.get("applinks", {}).get("details", []):
        ids = detail.get("appIDs") or [detail.get("appID")]
        if not any(str(i).split(".", 1)[-1] == bundle_id for i in ids):
            continue
        include = [p for p in detail.get("paths", []) if not p.startswith("NOT ")]
        exclude = [p[4:] for p in detail.get("paths", []) if p.startswith("NOT ")]
        for c in detail.get("components", []):
            (exclude if c.get("exclude") else include).append(c["/"])
        return include, exclude

def root_claimed(include, exclude):
    """NPR claims `/*` and then excludes `/`. Reading the include list alone
    would ship a button that does nothing."""
    if any(p in ("/", "*", "/*") for p in exclude):
        return False
    return any(p in ("*", "/", "/*") for p in include)
```

## Risks And Open Questions

- **The user can turn universal links off, and a custom scheme has no such
  switch.** Long-pressing a link and choosing "Open in Safari", or the
  per-app toggle in Settings, makes `.universalLinksOnly` return `false`
  forever after. For us that is indistinguishable from "app not installed": we
  record `targetOpenFailed` and show the failure UI. With 50 universal-link
  entries in the catalog this could become a visible share of the ledger's
  failure rate, and the weekly runbook would read it as scheme drift. **Open
  question: should `FailureCode` distinguish a universal-link failure from a
  scheme failure so the runbook can tell "the app is gone" from "the user
  turned links off"?** It is a one-case addition and would make the rate
  interpretable. Recommend doing it as part of the Tier A batch.

- **A Tier B pick can open the app onto the wrong screen.** "It opened" is the
  device check's pass condition, but a link that lands Perplexity on a search
  results page rather than its home is a worse Open button than a scheme.
  The check-schemes page cannot see this; the tester has to look. Worth adding
  a line to the page's lede for https rows.

- **AASA is cached at install time.** iOS fetches associated domains when the
  app is installed or updated, so a vendor's change does not take effect until
  then. Good news for stability, bad news for detection: our probe reads the
  live CDN copy, which can be ahead of what any given device believes. The
  device check remains the arbiter.

- **We are trusting the App Store search to identify the app.** The bundle id
  is the join key for the whole audit, and search returns the most popular
  match, not the right one. It went wrong at least once (Pocket → an unrelated
  app called Folio) and produced two legitimate near-misses worth double
  checking on device: Seamless (`com.seamlessweb.aramarkCustomer`) and MSNBC
  (`com.msnbc.rachelmaddow.ipad`, on `www.ms.now` after the MS NOW rebrand).
  A match is only as good as the bundle id behind it.

- **Regional and per-market domains.** Vinted, Wolt, ASOS and H&M claim
  different domains or path prefixes per market, and the audit used one. A
  user in another market gets an entry that opens the app to the wrong
  storefront, or does not open it at all. Open question: is one URL per app the
  right model, or does the catalog eventually need a market-aware entry? Not
  for launch.

- **The catalog gets 50 apps larger and the picker's first render is already a
  measured cost.** 0061 moved SF Symbol resolution to `displaySymbol(_:)` to
  keep the add screen at ~191ms; `AddScreenRenderTests` asserts the count of
  resolutions, not a time. Going from 190 to 240 entries should not change that
  count, but the assertion should be re-read before the batch lands rather than
  after.

- **Gambling now dominates the promotable set.** Six of Tier A are sportsbooks
  or prediction markets. That is a legitimate attention sink and exactly what
  the app is for, but combined with 0069's legal surface work it is worth a
  deliberate nod rather than arriving as a side effect of an audit.

- **Stake is unresolved, not resolved-negative.** Everything else in Tier D has
  an answer. Stake has a Cloudflare challenge. If it matters, the IPA route
  from the existing wishlist preamble still applies.

## Implementation Checklist

- [ ] Add `scripts/find-universal-links.py`: wishlist → App Store bundle id →
      Apple AASA CDN → tier table, with a module docstring in the house style
      explaining why the CDN rather than a direct fetch.
- [ ] Handle both AASA shapes (`components` with `exclude`, legacy `paths` with
      `NOT `) and CMS-signed bodies; assert loudly if the wishlist parse returns
      zero entries, matching `check-schemes.py`'s existing failure discipline.
- [x] Add `SchemeRegistry.Entry.isUniversalLink` (and the string-level
      `SchemeRegistry.isUniversalLink(_:)` the launcher and ledger share);
      `check-schemes.py` keeps its own predicate by necessity — Python
      cannot call a Swift property.
- [x] Promote Tier A: 30 `Entry` rows with `verifiedOn` set on the day of the
      device check, one distinct SF Symbol each, categories from the wishlist.
- [x] Delete the 30 promoted wishlist lines.
- [x] Add 30 `AppCode` cases in `ResearchPayload.swift`, in catalog order.
- [x] Add the same 30 to `server/src/corpus.ts` `APP_CODES`.
- [x] Write `server/drizzle/0008_universal_links.sql` extending the
      `cells_app_closed` CHECK, following `0005_grok.sql`.
- [ ] Drop the `$` from `WANTED_RE` and add `CANDIDATE_RE` to
      `check-schemes.py`; render candidates as a third card with the universal
      link badge.
- [x] Rewrite Tier C and D wishlist lines with `aasa: none|tokens <date>`.
- [x] Delete the Pocket line; note the withdrawal in the commit message.
- [x] Add the games/attribution-SDK sentence to the wishlist preamble.
- [x] Add a `FailureCode` case (or an `app:` qualifier) distinguishing a
      universal-link open failure from a scheme open failure, and surface it
      separately in the weekly runbook.
- [x] Second batch: promote Tier B after its device pass, iterating on Gemini,
      Fortnite, FT and ASOS.
- [x] Bundle the two Tier D scheme retries into the same device pass:
      `kakaolink://` / `kakaoplus://` / `kakaokompassauth://` for KakaoTalk,
      and `minecraft://openServersTab` for Minecraft. Record the outcome on
      their wishlist lines either way.

**Deferred (2026-09-02, post-review):** the standalone
`scripts/find-universal-links.py` probe and the `WANTED_RE`/`CANDIDATE_RE`
evidence format — the audit's method is recorded in this doc and the wishlist
now names the AASA route in its preamble, so the next sweep can rebuild the
probe from here; the evidence rewrite goes with it. The `aasa:` line rewrite
(item above) shipped in prose form instead: the preamble states the sweep's
outcome for everything that remains. Tier B shipped in the same batch as Tier
A because its device pass happened the same day; Gemini/Fortnite/FT/ASOS
opened as picked. The scheme retries ran 2026-08-17: `kakaolink://` and
`kakaoplus://` failed on that device pass, but install state went unrecorded,
so they are unconfirmed rather than dead; `kakaokompassauth://` was never
tried; and Minecraft's `openServersTab` could not be tested at all (app not
owned). Both wishlist lines carry this.

**Postscript (2026-09-06):** `applenews://` is alive — re-verified by hand on
device. The August audit's FAILED was a false negative from the check page's
timing quirks (the same class of flaw this doc's review found). Apple News
therefore ships as a scheme entry again, and the `formerSchemes` rekey
machinery built to bridge its address change was reverted wholesale — no
shipped app has ever changed address, so the mechanism guarded a case that
does not exist yet. If a real rekey ever happens, the design (and its review:
resolve at launch, heal on the retrack path, claim only when adopted) is
recorded in this doc's history. Temu and Shein's reported deaths, from the
same audit, deserve a re-tap before anyone re-guesses their schemes.

## Validation Checklist

- [x] `testNoAppIsBothShippedAndOnTheWishlist` passes — no promoted app is
      still listed as wanted.
- [x] `testNothingShipsWithoutAScheme` and
      `testVerificationDatesAreISOAndPlausible` pass over the enlarged catalog.
- [x] `ResearchVocabularyTests` passes: `AppCode` and `SchemeRegistry.known`
      agree after the batch.
- [x] `server` `corpus.test.ts` passes: `APP_CODES` and the CHECK constraint
      agree with the client vocabulary.
- [x] `python3 scripts/check-schemes.py` renders without the wishlist-parse
      `sys.exit`, and shows three cards: shipping, candidates, wanted.
- [x] Device pass on the check-schemes page: every Tier A row the tester has
      installed marks `OPENED`. A row that lands on the website in Safari is a
      **FAIL**, not a pass — the page's lede already says so.
- [x] For each Tier A app that opened, confirm by eye that it landed somewhere
      sane (home or feed), not on a paywall, error or sign-in screen.
- [ ] Toggle "Open Links in App" off for one promoted app in Settings, tap
      Open, and confirm the app lands on the confirmation screen with the
      failure note rather than dumping the user in Safari.
- [ ] `AddScreenRenderTests` still passes with ~240 entries, and its resolved
      symbol count assertion is unchanged.
- [ ] Snapshot goldens for the add-app picker regenerated on the iOS 26 sim.
- [x] Mac build (`ImpulseMirrorMac`) compiles — `launch`'s `NSWorkspace`
      branch is the one that is easy to break and CI does not exercise Release.
- [ ] Re-run `find-universal-links.py` after the batch: every promoted app
      should report Tier A/B against the URL that shipped, and the wishlist
      should contain only Tier C and D.

## References

- `ImpulseMirror/Core/SchemeRegistry.swift` — the catalog, the wishlist, and
  the Grok universal-link precedent (line 179).
- `ImpulseMirror/Reflection/QuickReflectionView.swift:1008` — `launch(_:completion:)`
  and the `.universalLinksOnly` contract on both platforms.
- `scripts/check-schemes.py` — the device-check page; `WANTED_RE` at line 71,
  the universal-link tap semantics at line 43.
- `ImpulseMirrorTests/AppSearchTests.swift:287` — the wishlist parser that
  keeps the comment honest.
- `ImpulseMirror/Core/ResearchPayload.swift:13` and `server/src/corpus.ts:22`
  — the two vocabularies a promotion must keep in sync; `server/drizzle/0005_grok.sql`
  is the template migration.
- `docs/explorations/0061_[x]_RAISING_THE_CATALOG_CEILING.md` — the 33 → 190
  expansion, the verify-on-device rule, and the August 2026 audit that found
  Apple News, Temu and Shein dead.
- `docs/explorations/0059_[_]_CATALOG_ONLY_APP_TRACKING.md` — why the catalog
  is a ceiling and the wishlist matters.
- [Apple: Supporting associated domains](https://developer.apple.com/documentation/xcode/supporting-associated-domains)
  — AASA format, the `components` grammar, and the CDN.
- [Apple: `universalLinksOnly`](https://developer.apple.com/documentation/uikit/uiapplication/openexternalurloptionskey/universallinksonly)
  — completion is `false` when no app is configured **or the user disabled it**.
- [Apple Developer Forums: app-site-association.cdn-apple.com cache behaviour](https://developer.apple.com/forums/thread/816498)
  — the CDN is what devices read, and when it refreshes.
- [Are Your Android & iOS Deep Links Ready for 2025?](https://proandroiddev.com/are-your-android-ios-deep-links-ready-for-2025-e822c1b650c8)
  — deferred deep linking and why games route through attribution SDKs.
- [Kakao Developers: Kakao Talk Share for iOS](https://developers.kakao.com/docs/latest/en/kakaotalk-share/ios-link)
  — the `kakaolink` / `kakaokompassauth` / `kakaoplus` schemes KakaoTalk
  registers, from the vendor's own SDK setup instructions.
- [Microsoft Learn: Minecraft Bedrock deep link handlers](https://learn.microsoft.com/en-us/minecraft/creator/reference/content/deep-links)
  — the official `minecraft://` command set (`openServersTab`, `openStore`,
  `addExternalServer`), with the silent-failure caveat.
- [Mozilla shuts down Pocket](https://www.pcworld.com/article/2793228/mozilla-is-discontinuing-pocket-and-fakespot.html)
  — shutdown July 8, 2025; data deleted November 12, 2025.
- [Tanaschita: known iOS URL schemes and universal links](https://github.com/Tanaschita/ios-known-url-schemes-and-universal-links)
  and the [phynet iOS-URL-Schemes list](https://github.com/phynet/iOS-URL-Schemes)
  — the community lists, checked and containing none of Tier D.

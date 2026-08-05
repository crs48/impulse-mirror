import Foundation

/// Known apps as an enum, so an unknown or user-typed app collapses to `.other`
/// instead of leaking a name (0052). Kept in sync with `SchemeRegistry.known` by
/// `ResearchVocabularyTests` — if someone adds a tracked app and forgets this
/// list, the test fails rather than the corpus silently reporting `.other`.
enum AppCode: String, Codable, CaseIterable, Sendable {
    // One code per app, no buckets (0061). The catalog grew to ~190 and
    // this list grew with it: a bucket would be a permanent loss of
    // resolution to buy a temporary gain in publishability, and an app too
    // thin to publish this year may not be next year. The consequence,
    // accepted and documented in RESEARCH_METHODOLOGY.md: the published
    // slice is the popular head of the catalog, not everything tracked.
    //
    // Kept in sync with `SchemeRegistry.known` by `ResearchVocabularyTests`.
    // Social & feed
    case instagram
    case tiktok
    case x
    case reddit
    case facebook
    case threads
    case snapchat
    case pinterest
    case linkedin
    case tumblr
    case bereal
    case nextdoor
    case quora
    case rednote
    case bluesky
    case mastodon
    // Video & streaming
    case youtube
    case netflix
    case twitch
    case disney
    case hulu
    case vimeo
    case appletv
    case primevideo
    case max
    case crunchyroll
    case plex
    case peacock
    case paramount
    case kick
    case tubi
    // Music & audio
    case spotify
    case applemusic
    case soundcloud
    case audible
    case overcast
    case tidal
    case pandora
    case youtubemusic
    case pocketcasts
    case amazonmusic
    // Messaging
    case whatsapp
    case messenger
    case telegram
    case discord
    case slack
    case imessage
    case signal
    case viber
    case teams
    case wechat
    case line
    case kakaotalk
    case groupme
    // Mail
    case gmail
    case outlook
    case spark
    case protonmail
    case yahoomail
    case fastmail
    case applemail
    case superhuman
    case hey
    // AI & chat
    case chatgpt
    case claude
    case gemini
    case grok
    case perplexity
    case copilot
    case deepseek
    case metaai
    case characterai
    case replika
    // News & reading
    case applenews
    case substack
    case medium
    case pocket
    case applebooks
    case nyt
    case bbcnews
    case flipboard
    case feedly
    case kindle
    case wikipedia
    case washingtonpost
    case theguardian
    case libby
    case googlenews
    case cnn
    case reuters
    case apnews
    case bloomberg
    case wsj
    case financialtimes
    case npr
    case aljazeera
    case skynews
    case groundnews
    case smartnews
    case newsbreak
    case foxnews
    case newsmax
    case msnbc
    case politico
    case thehill
    // Games
    case clashofclans
    case wordswithfriends
    case roblox
    case minecraft
    case candycrushsaga
    case royalmatch
    case monopolygo
    case coinmaster
    case gardenscapes
    case homescapes
    case toonblast
    case township
    case hayday
    case clashroyale
    case brawlstars
    case pokémongo
    case genshinimpact
    case honkaistarrail
    case marvelsnap
    case dicedreams
    case solitairegrandharvest
    case bingoblitz
    case eightBallPool = "8ballpool"
    case chesscom
    case nytgames
    case subwaysurfers
    case fortnite
    case callofdutymobile
    case pubgmobile
    case freefire
    case amongus
    // Shopping
    case amazon
    case ebay
    case temu
    case shein
    case walmart
    case etsy
    case target
    case aliexpress
    case poshmark
    case depop
    case vinted
    case mercari
    case stockx
    case asos
    case zara
    case hm
    case bestbuy
    case costco
    case wayfair
    case sephora
    // Finance & trading
    case venmo
    case paypal
    case cashapp
    case coinbase
    case robinhood
    case revolut
    case binance
    case cryptocom
    case webull
    case etrade
    case fidelity
    case monzo
    // Sports
    case espn
    case nba
    case nfl
    case theathletic
    case bleacherreport
    case sofascore
    case fotmob
    case thescore
    // Gambling & prediction
    case draftkings
    case fanduel
    case bet365
    case stake
    case betmgm
    case caesars
    case espnbet
    case fanatics
    case prizepicks
    case underdog
    case sleeper
    case polymarket
    case kalshi
    // Dating
    case tinder
    case hinge
    case bumble
    case grindr
    case okcupid
    case match
    case feeld
    case raya
    case coffeemeetsbagel
    case happn
    case scruff
    // Habit & streak
    case duolingo
    case strava
    case myfitnesspal
    case applefitness
    case finch
    // Food delivery
    case doordash
    case ubereats
    case deliveroo
    case instacart
    case justeat
    case grubhub
    case postmates
    case seamless
    case wolt
    case zomato
    case swiggy
    case starbucks
    // Browsing & lurking
    case zillow
    case redfin
    case rightmove
    case autotrader

    // NOTE (0052 risk): dating apps. A published inference of the form "people
    // reach for <dating app> at 11pm" borders an Art. 9 inference about sex
    // life. 0061 quadrupled this category and added Grindr and Scruff, which
    // are *more* directly Art. 9 than the original three: orientation rather
    // than sex life. All of them are collected because the registry tracks
    // them, and all are withheld from publication by the server's publishable
    // views (the `WHERE app_code NOT IN (...)` clauses in server/drizzle) —
    // there is no client-side gate, deliberately: withholding is a publish-time
    // policy.

    /// Anything not on the shipped list. **Never a display name.**
    ///
    /// 0059 deleted the iOS custom-app form, so no iOS surface can mint a new
    /// off-registry name any more. This case and the collapse below are still
    /// **live**, and a remnant sweep must not read them as dead: targets a
    /// pre-0059 build created are grandfathered and still contribute, macOS
    /// tracks by bundle id with arbitrary display names (0034), and a deleted
    /// target reaches `init` as `nil`.
    case other

    /// Unknown or user-typed names collapse to `.other`. The registry is the
    /// allowlist; anything off it is not a value we are willing to learn.
    init(displayName: String?) {
        guard let name = displayName.map(AppCode.normalize),
              let known = AppCode(rawValue: name)
        else { self = .other; return }
        self = known
    }

    /// `SchemeRegistry` display names are human-facing ("Apple News", "Disney+",
    /// "eBay"); codes are lowercase and punctuation-free.
    static func normalize(_ displayName: String) -> String {
        displayName.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

/// The category a reach belongs to (0061). Mirrors `SchemeRegistry.Category`
/// one-for-one and is sent on **every** cell, which buys two things.
///
/// First, and the reason it exists: a category is enough signal for the
/// sensitive corners of the catalog, so those apps can be **bucketed on the
/// device** and never sent as themselves. See `bucketsOnDevice`.
///
/// Second, k-anonymity. A category cell is fat where a per-app cell is thin,
/// so "shopping at 11pm" clears the publication floor that forty individual
/// retail apps never would. The long tail contributes instead of vanishing.
enum CategoryCode: String, Codable, CaseIterable, Sendable {
    case social, video, music, messaging, mail, ai, news, games, shopping
    case finance, sports, gambling, dating, habit, delivery, browsing
    /// Off-registry, and grandfathered pre-0059 customs.
    case other

    init(_ category: SchemeRegistry.Category?) {
        guard let category, let code = CategoryCode(rawValue: category.rawValue) else {
            self = .other; return
        }
        self = code
    }

    /// Categories whose apps are reported **only** by category.
    ///
    /// Not a legal requirement, and worth being precise about why, because an
    /// earlier draft of 0061 got this wrong: a *published* finding here is
    /// aggregate statistics over >= 50 contributions with no identifier
    /// anywhere, which is not personal data at all, so Art. 9 does not reach
    /// it. What bucketing protects is the other end — the single weekly
    /// payload, the only place the data is ever about one person. Sending
    /// "dating" instead of "grindr" means the sensitive specific never leaves
    /// the phone, which is a better guarantee than sending it and promising
    /// not to publish it.
    ///
    /// - `dating`: a specific app can infer orientation, not merely that
    ///   someone dates.
    /// - `news`: a specific outlet can infer political leaning, which is its
    ///   own Art. 9 category. The category alone infers nothing — reaching
    ///   for news at 2am is a fact about attention, not about politics.
    static let bucketsOnDevice: Set<CategoryCode> = [.dating, .news]

    var bucketsOnDevice: Bool { Self.bucketsOnDevice.contains(self) }
}

/// The **only** shape that may leave the device for research (0052, slimmed 0054).
/// The 0045-era placeholder dimensions (`reason`, always "none"; `deliberation`,
/// always "quick") are gone — agreed at the 0052 sync-up: the corpus carries only
/// what is measured. `Reach.reflection` (the user's own words) has **no
/// representation in this file**.
///
/// Every field is drawn from a closed vocabulary or is a coarse bucket. There is
/// deliberately no `String` anywhere in this struct except `week` and
/// `appVersion`, and **no identifier of any kind**: no install UUID, no IDFV, no
/// rotating salt, no `originalTransactionId`. That is what earns Apple's "Data Not
/// Linked to You" — their bar excludes re-linking via a pseudonym we hold
/// server-side, and `server/`'s `entitlements` table already holds one, so the
/// corpus has to be joinless by construction.
///
/// One payload per device per **week**, sent from the Sunday close-out. A
/// per-event stream would leak when the user is on their phone — itself the
/// product's data.
struct ResearchPayload: Codable, Equatable, Sendable {
    /// Bump when the shape changes; the server rejects unknown versions rather
    /// than coercing them. 2 since 0054: cells slimmed to app × hour × reaches
    /// (the placeholder reason/deliberation dimensions and the opens count are
    /// gone — none of them was a measurement we cared about).
    var schema: Int = 4

    /// ISO week, not a date — "2026-W30". Coarser than a timestamp on purpose.
    var week: String
    /// Marketing version only. No build number, no device model, no OS point
    /// release: the triple (model, OS, locale) is a fingerprint.
    var appVersion: String
    /// So iOS and Mac trends are separable. Two values.
    var platform: Platform
    /// The week's reaches, bucketed. Never a log, never a row per reflection.
    var cells: [Cell]

    enum Platform: String, Codable, Sendable { case iOS, macOS }

    /// One aggregated bucket: "8 reaches for app 3 at hour 23." A count, not an
    /// event.
    struct Cell: Codable, Equatable, Sendable {
        /// The app, or **nil** when its category buckets on device: the whole
        /// point is that no dating or news app is ever named in a payload.
        /// A nil here is not missing data, it is data we chose not to take.
        var app: AppCode?
        var category: CategoryCode
        var hour: Int
        var reaches: Int
    }
}

extension ResearchPayload {
    /// The ISO-week label for a date — the only temporal resolution we collect.
    static func isoWeek(_ date: Date, calendar: Calendar = .iso8601) -> String {
        let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d",
                      comps.yearForWeekOfYear ?? 0, comps.weekOfYear ?? 0)
    }

    static var currentPlatform: Platform {
        #if os(macOS)
        .macOS
        #else
        .iOS
        #endif
    }

    /// Project a week's reaches into the research shape.
    ///
    /// This is the privacy argument *and* the engineering one: nothing new is
    /// collected. The reaches exist because the user asked for a weekly review;
    /// this is a strictly lossy redaction of the same rows.
    ///
    /// Exclusions, in order of importance:
    ///  1. **Every web target** — a domain is unbounded and effectively a
    ///     fingerprint, so no web reach is ever represented. A `nil` target is
    ///     excluded too: unknown provenance is not a licence to include.
    ///  2. **Unknown apps → `.other`**, so no display name can escape.
    ///  3. **Every free-text field**: `Reach.reflection`, transcripts. None has a
    ///     field to travel in.
    ///  4. **Manual/journaling sessions** — never reaches, per the
    ///     `MirrorStats.reaches` counting rule (0054).
    ///  5. **Demo surfaces** (`onboardingDemo`, `preview`, `demoSeed`) — DEBUG
    ///     seed data must never ship as research, consent or not (0054 review).
    ///
    /// (The per-target `isSensitive` exclusion left with the flag itself — 0054
    /// went flat. Names were never at risk: unregistered apps collapse to
    /// `.other`, and dating-app codes are withheld at publish, server-side.)
    @MainActor
    static func build(from reaches: [Reach],
                      week: String,
                      appVersion: String = Bundle.main
                        .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
        -> ResearchPayload? {
        let demo: Set<String> = [Surface.onboardingDemo.rawValue,
                                 Surface.preview.rawValue,
                                 Surface.demoSeed.rawValue]
        let eligible = MirrorStats.reaches(reaches).filter { r in   // (4)
            r.webTarget == nil && r.target != nil       // (1)
                && !demo.contains(r.surface)            // (5)
        }
        guard !eligible.isEmpty else { return nil }

        // The category of a tracked app, by display name. Grandfathered and
        // off-registry targets have none and land in `.other`.
        let categoryByName = Dictionary(
            SchemeRegistry.known.map { ($0.name, $0.category) },
            uniquingKeysWith: { first, _ in first })

        struct Key: Hashable { let app: AppCode?, category: CategoryCode, hour: Int }
        var buckets: [Key: Int] = [:]
        for r in eligible {
            let name = r.target?.displayName
            let category = CategoryCode(name.flatMap { categoryByName[$0] })
            // THE bucketing step (0061). A dating or news app contributes its
            // category and nothing else: `app` is nil, and the specific app
            // never leaves the device. Everywhere else keeps per-app detail.
            let app = category.bucketsOnDevice ? nil : AppCode(displayName: name)   // (2)
            let key = Key(app: app, category: category,
                          hour: Calendar.current.component(.hour, from: r.at))
            buckets[key, default: 0] += 1
        }

        let cells = buckets
            .map { key, reaches in
                Cell(app: key.app, category: key.category,
                     hour: key.hour, reaches: reaches)
            }
            // Sorted so the payload is deterministic — and so its byte order
            // carries no information about the order things happened in.
            // Category first, since a bucketed cell has no app to sort on.
            .sorted {
                ($0.category.rawValue, $0.app?.rawValue ?? "", $0.hour)
                    < ($1.category.rawValue, $1.app?.rawValue ?? "", $1.hour)
            }

        return ResearchPayload(week: week, appVersion: appVersion,
                               platform: currentPlatform, cells: cells)
    }
}

extension Calendar {
    /// ISO-8601 weeks: Monday-first, week 1 contains the first Thursday. Using
    /// `.current` here would make the same week label mean different things on
    /// two devices.
    static var iso8601: Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        return cal
    }
}

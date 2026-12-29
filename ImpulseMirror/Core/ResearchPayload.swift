import Foundation

// PARKED (0066). The corpus is deferred for launch: the opt-in lives behind
// `#if DEBUG` in `DiagnosticsView`, consent defaults off, and nothing in a
// release build can turn it on — so this payload is only ever built by debug
// builds and tests. Not dead code. Its tests still run and still hold it to the
// three-copies-in-sync rule; un-parking is deleting one `#if DEBUG` pair.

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
    case skool
    // Video & streaming
    case youtube
    case netflix
    case twitch
    case disney
    case hulu
    case vimeo
    case appletv
    case primevideo
    case crunchyroll
    case plex
    case peacock
    case kick
    case tubi
    case max
    case paramount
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
    case groupme
    case line
    // Mail
    case gmail
    case outlook
    case spark
    case protonmail
    case yahoomail
    case applemail
    case superhuman
    case hey
    // AI & chat
    case chatgpt
    case claude
    case deepseek
    case grok
    case gemini
    case perplexity
    case copilot
    case metaai
    case characterai
    case replika
    // News & reading
    case substack
    case medium
    case applebooks
    case nyt
    case flipboard
    case feedly
    case kindle
    case wikipedia
    case googlenews
    case cnn
    case bloomberg
    case aljazeera
    case skynews
    case smartnews
    case newsbreak
    case applenews
    case apnews
    case reuters
    case washingtonpost
    case theguardian
    case wsj
    case financialtimes
    case groundnews
    case newsmax
    case libby
    case foxnews
    case npr
    case cnbc
    // Games
    case clashofclans
    case roblox
    case candycrushsaga
    case royalmatch
    case monopolygo
    case coinmaster
    case homescapes
    case toonblast
    case township
    case hayday
    case clashroyale
    case brawlstars
    case pokémongo
    case honkaistarrail
    case marvelsnap
    case bingoblitz
    case subwaysurfers
    case freefire
    case amongus
    case chesscom
    case nytgames
    case fortnite
    // Shopping
    case amazon
    case ebay
    case walmart
    case etsy
    case target
    case aliexpress
    case poshmark
    case depop
    case stockx
    case zara
    case costco
    case vinted
    case mercari
    case hm
    case sephora
    case wayfair
    case bestbuy
    case asos
    // Finance & trading
    case venmo
    case paypal
    case cashapp
    case coinbase
    case robinhood
    case revolut
    case etrade
    case fidelity
    case webull
    case monzo
    // Sports
    case espn
    case theathletic
    case fotmob
    case thescore
    case nba
    case nfl
    // Gambling & prediction
    case sleeper
    case polymarket
    case kalshi
    case draftkings
    case fanduel
    case bet365
    case prizepicks
    // Dating
    case tinder
    case hinge
    case bumble
    case grindr
    case okcupid
    case feeld
    case raya
    case happn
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
    case postmates
    case zomato
    case swiggy
    case starbucks
    case grubhub
    case seamless
    case wolt
    // Browsing & lurking
    case zillow
    case redfin
    case rightmove
    case autotrader
    case chrome
    case safari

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
    /// Four things land here: a mirror the person named themself (0094), whose
    /// name `ResearchPayload.build` never even looks up; a custom target from
    /// before 0059; a Mac app, tracked by bundle id under any display name
    /// (0034); and a deleted target, which reaches `init` as `nil`.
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
    /// Anything the registry does not list. See `AppCode.other`.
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
    ///  5. **Demo surfaces** (`preview`, `demoSeed`) — DEBUG seed data must
    ///     never ship as research, consent or not (0054 review). A third,
    ///     `onboardingDemo`, left with the flow that wrote it (0072).
    ///
    /// (The per-target `isSensitive` exclusion left with the flag itself — 0054
    /// went flat. Names were never at risk: unregistered apps collapse to
    /// `.other`. The server-side withhold list this comment used to cite is
    /// retired — dating and news now bucket on the device, below, which is a
    /// stronger guarantee than sending the app and promising not to publish.)
    @MainActor
    static func build(from reaches: [Reach],
                      week: String,
                      appVersion: String = Bundle.main
                        .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
        -> ResearchPayload? {
        let demo: Set<String> = [Surface.preview.rawValue,
                                 Surface.demoSeed.rawValue]
        let eligible = MirrorStats.reaches(reaches).filter { r in   // (4)
            r.webTarget == nil && r.target != nil       // (1)
                && !demo.contains(r.surface)            // (5)
        }
        guard !eligible.isEmpty else { return nil }

        // The category of a tracked app, by display name. Off-registry targets
        // have none and land in `.other`.
        let categoryByName = Dictionary(
            SchemeRegistry.known.map { ($0.name, $0.category) },
            uniquingKeysWith: { first, _ in first })

        struct Key: Hashable { let app: AppCode?, category: CategoryCode, hour: Int }
        var buckets: [Key: Int] = [:]
        for r in eligible {
            // A name a person typed is not looked up at all (0094): the catalog
            // can learn an app of that name later, and a private name would
            // then start going out as that app's code.
            let name = r.target.flatMap { $0.isCustom ? nil : $0.displayName }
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

import Foundation

/// Known apps as an enum, so an unknown or user-typed app collapses to `.other`
/// instead of leaking a name (0052). Kept in sync with `SchemeRegistry.known` by
/// `ResearchVocabularyTests` — if someone adds a tracked app and forgets this
/// list, the test fails rather than the corpus silently reporting `.other`.
enum AppCode: String, Codable, CaseIterable, Sendable {
    case instagram, tiktok, x, reddit, facebook, threads, snapchat, pinterest
    case linkedin, tumblr, bereal, youtube, netflix, twitch, disney, hulu
    case spotify, whatsapp, messenger, telegram, discord, slack, imessage
    case applenews, substack, medium, amazon, ebay, temu, shein
    // NOTE (0052 risk): dating apps. A published inference of the form "people
    // reach for <dating app> when lonely at 11pm" is an Art. 9 inference about
    // sex life, which is a *different* special category from the mood one the
    // exploration analysed. These codes are collected because the registry
    // tracks them, but see `ResearchPolicy.publishable` — they are withheld from
    // the publish path until that question is settled.
    case tinder, hinge, bumble
    /// Anything not on the shipped list. **Never a display name.**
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

    /// The dating apps, held back from publication. See the note above.
    static let withheldFromPublication: Set<AppCode> = [.tinder, .hinge, .bumble]
}

/// Mirrors `CanonicalReason.catalog` exactly — 13 keys, closed. A custom
/// free-text reason arrives here already canonicalized by `CanonicalTagger`;
/// `reasonLabel` (the user's own words) has **no representation in this file**.
enum ReasonCode: String, Codable, CaseIterable, Sendable {
    case bored, seeking, habit, avoidance, lonely, anxious, tired
    case connect, desire, notification, `break`, checking, other
    /// No reason picked.
    case none
}

/// Decision time as a bucket, never seconds — a precise duration is a behavioural
/// fingerprint, and three buckets answer every question we would actually ask.
enum Deliberation: String, Codable, CaseIterable, Sendable {
    case quick, considered, long

    init(seconds: Double) {
        self = seconds < 5 ? .quick : (seconds < 30 ? .considered : .long)
    }
}

/// The **only** shape that may leave the device for research (0052).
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
    /// than coercing them.
    var schema: Int = 1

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

    /// One aggregated bucket: "8 reaches for app 3 at hour 23 because `lonely`,
    /// 6 of which opened." A count, not an event.
    struct Cell: Codable, Equatable, Sendable {
        var app: AppCode
        var reason: ReasonCode
        var hour: Int
        var reaches: Int
        var opens: Int
        var deliberation: Deliberation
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

    /// Project a week's attempts into the research shape.
    ///
    /// This is the privacy argument *and* the engineering one: nothing new is
    /// collected. The attempts exist because the user asked for a weekly review;
    /// this is a strictly lossy redaction of the same rows.
    ///
    /// Exclusions, in order of importance:
    ///  1. **`isSensitive` targets** — the 0041 privacy floor. A `nil` target is
    ///     excluded too: unknown provenance is not a licence to include.
    ///  2. **Every web target** — a domain is unbounded and effectively a
    ///     fingerprint, so no `WebVisit` is ever represented.
    ///  3. **Unknown apps → `.other`**, so no display name can escape.
    ///  4. **Every free-text field**: `reasonLabel`, transcripts, journal entries,
    ///     `nodePath`, `treeId`. None has a field to travel in.
    ///  5. **Manual/journaling sessions** — not reaches, per `isCountedReach`.
    @MainActor
    static func build(from attempts: [Attempt],
                      week: String,
                      appVersion: String = Bundle.main
                        .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
        -> ResearchPayload? {
        let eligible = attempts.filter { a in
            a.webTarget == nil                          // (2)
                && (a.target?.isSensitive == false)     // (1) — nil ⇒ excluded
                && a.isCountedReach                     // (5)
        }
        guard !eligible.isEmpty else { return nil }

        struct Key: Hashable {
            let app: AppCode, reason: ReasonCode, hour: Int, deliberation: Deliberation
        }
        var buckets: [Key: (reaches: Int, opens: Int)] = [:]
        for a in eligible {
            let key = Key(app: AppCode(displayName: a.target?.displayName),   // (3)
                          reason: ReasonCode(rawValue: a.canonicalKey ?? "") ?? .none,
                          hour: Calendar.current.component(.hour, from: a.startedAt),
                          deliberation: Deliberation(seconds: a.secondsToDecide))
            var cell = buckets[key] ?? (0, 0)
            cell.reaches += 1
            if Outcome.allOpens.contains(a.outcome) { cell.opens += 1 }
            buckets[key] = cell
        }

        let cells = buckets
            .map { key, v in
                Cell(app: key.app, reason: key.reason, hour: key.hour,
                     reaches: v.reaches, opens: v.opens, deliberation: key.deliberation)
            }
            // Sorted so the payload is deterministic — and so its byte order
            // carries no information about the order things happened in.
            .sorted {
                ($0.app.rawValue, $0.reason.rawValue, $0.hour)
                    < ($1.app.rawValue, $1.reason.rawValue, $1.hour)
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

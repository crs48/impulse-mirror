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

/// The closed reason vocabulary the server accepts. **Currently every cell is
/// sent as `.none`** (0045 merge): the app no longer collects a reason bucket
/// from the user (free-text reflection replaced the reason grid), and the
/// on-device tagger's derived buckets are unvalidated — not accurate enough to
/// publish as if user-reported. The vocabulary is kept so the wire shape and the
/// server enum stay aligned while the reason dimension's future is decided (see
/// 0052's "Model note"). `Reach.reflection` (the user's own words) has **no
/// representation in this file**.
enum ReasonCode: String, Codable, CaseIterable, Sendable {
    case bored, seeking, habit, avoidance, lonely, anxious, tired
    case connect, desire, notification, `break`, checking, other
    /// No reason collected.
    case none
}

/// Decision time as a bucket — the server's closed vocabulary, unchanged.
///
/// **Since the 0045 merge every cell is sent as the constant `.quick`, and the
/// value carries NO signal.** The `Reach`/`Open` model records no decision
/// timing (`secondsToDecide` is gone), and an approximation from reach→open
/// gaps would be deep-link latency, not thinking time. A constant placeholder
/// keeps the deployed server's strict schema satisfied without a server change;
/// being constant, it is trivially excludable from analysis — and MUST be
/// (`RESEARCH_METHODOLOGY.md` says so in bold). Re-adding real timing is a
/// model decision for the 0052 sync-up, not a projection here.
enum Deliberation: String, Codable, CaseIterable, Sendable {
    case quick, considered, long

    /// The constant placeholder every cell currently carries.
    static let placeholder: Deliberation = .quick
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
    /// than coercing them. Still 1: the 0045 merge changed *values* (reason
    /// always `.none`, deliberation a constant placeholder), not the shape.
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

    /// One aggregated bucket: "8 reaches for app 3 at hour 23, 6 of which
    /// opened." A count, not an event. `opens` counts reaches that opened
    /// (opens ⊆ reaches), not raw foreground events — same rule as the digest.
    struct Cell: Codable, Equatable, Sendable {
        var app: AppCode
        var reason: ReasonCode           // always .none for now — see the enum note
        var hour: Int
        var reaches: Int
        var opens: Int
        var deliberation: Deliberation   // constant placeholder, no signal — see the enum note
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
    ///  1. **`isSensitive` targets** — the 0041 privacy floor. A `nil` target is
    ///     excluded too: unknown provenance is not a licence to include.
    ///  2. **Every web target** — a domain is unbounded and effectively a
    ///     fingerprint, so no `WebVisit` is ever represented.
    ///  3. **Unknown apps → `.other`**, so no display name can escape.
    ///  4. **Every free-text field**: `Reach.reflection`, transcripts. None has a
    ///     field to travel in.
    ///  5. **Manual/journaling sessions** — not reaches unless they opened, per
    ///     the `MirrorStats.reaches` counting rule.
    @MainActor
    static func build(from reaches: [Reach],
                      week: String,
                      appVersion: String = Bundle.main
                        .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
        -> ResearchPayload? {
        let eligible = MirrorStats.reaches(reaches).filter { r in   // (5)
            r.webTarget == nil                          // (2)
                && (r.target?.isSensitive == false)     // (1) — nil ⇒ excluded
        }
        guard !eligible.isEmpty else { return nil }

        struct Key: Hashable { let app: AppCode, hour: Int }
        var buckets: [Key: (reaches: Int, opens: Int)] = [:]
        for r in eligible {
            let key = Key(app: AppCode(displayName: r.target?.displayName),   // (3)
                          hour: Calendar.current.component(.hour, from: r.at))
            var cell = buckets[key] ?? (0, 0)
            cell.reaches += 1
            if !r.opens.isEmpty { cell.opens += 1 }   // converted reach, opens ⊆ reaches
            buckets[key] = cell
        }

        let cells = buckets
            .map { key, v in
                Cell(app: key.app, reason: ReasonCode.none, hour: key.hour,
                     reaches: v.reaches, opens: v.opens,
                     deliberation: .placeholder)
            }
            // Sorted so the payload is deterministic — and so its byte order
            // carries no information about the order things happened in.
            .sorted { ($0.app.rawValue, $0.hour) < ($1.app.rawValue, $1.hour) }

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

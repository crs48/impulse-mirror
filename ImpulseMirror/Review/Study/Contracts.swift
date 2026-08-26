import Foundation

/// The v2 study contracts (0083 WP0) — the Swift mirror of the frozen
/// interface everything in the study pipeline codes against:
/// `Packs/Schemas/*.schema.json` (shapes), `Packs/taxonomy.json` (ids), and
/// `server/src/contracts/study.ts` (the desk's wire answers).
///
/// Three mirrors, one source of truth: the taxonomy file. `StudyContractsTests`
/// sync-checks `ClusterID` against it, the server test does the same for the
/// zod side, so drift in any mirror fails a build before it confuses a report.
///
/// Contract changes are their own reviewed PRs (0083 integration protocol) —
/// never a side effect of a feature branch. Gate decisions baked in here:
/// D2 (no turn-back anything), D3 (share-card title is the user's pick from
/// `quotes.top`), D5 (seven families).

// MARK: - Taxonomy

/// Every id a classification may carry (0078, frozen). `unclassified` is the
/// model's first-class "I don't know": it counts toward totals and never
/// enters a sentence. Decoding an unknown id THROWS — a whole desk answer
/// batch is rejected rather than one row being quietly misfiled.
enum ClusterID: String, Codable, CaseIterable, Sendable {
    // Core — every family.
    case gap, avoid, share, alone, check, blank
    // social_feed
    case status, closeFriends = "close_friends", create
    // video
    case oneMore = "one_more", learn
    // dating
    case replies, validation, intent
    // llm
    case unblock, stall, think, company
    // messaging
    case replyAnxiety = "reply_anxiety", poke
    // email
    case triage, inboxIdentity = "inbox_identity"
    // games
    case escape, oneMoreRun = "one_more_run"
    // Reserved.
    case unclassified
}

/// The seven families (0078). An app has exactly one primary family.
enum StudyFamily: String, Codable, CaseIterable, Sendable {
    case socialFeed = "social_feed"
    case video, dating, llm, messaging, email, games
}

// MARK: - Report skeleton

/// The 15 canonical section keys, in canonical order (0081 mapping table,
/// gate D2: `turnbacks` is cut, not hidden). The renderer emits every key
/// exactly once with a `hidden` flag — that is what makes two weeks diff to
/// nothing but slot values (0078's invariant).
enum SectionKey: String, Codable, CaseIterable, Sendable {
    case header
    case sortSummary = "sort_summary"
    case counts
    case rhythm          // hidden below 40 reaches
    case reasons
    case quotes
    case answersEcho = "answers_echo"   // hidden without a baseline
    case anomalies       // hidden with no answered questions
    case doors           // hidden without a sort
    case shareCard = "share_card"
    case intention
    case fullRecord = "full_record"
    case footer
    case delta           // week 2+; stub in v1
    case archive         // on-device stub

    /// Canonical order == declaration order.
    static var canonicalOrder: [SectionKey] { allCases }
}

// MARK: - Week instance (renderer input)

/// One study week, as the renderer may know it. Mirrors
/// `week_instance.schema.json`; see that file for the band conventions
/// (late spans midnight; 02–05 is bandless; σ=0 → z=0) and the deliberate
/// absences (no turn-backs, no visit lengths — D2 / 0054).
struct WeekInstance: Codable, Equatable, Sendable {
    struct Study: Codable, Equatable, Sendable {
        var appId: String
        var appName: String
        var packId: String
        var family: StudyFamily
        var weekIndex: Int
        var startsOn: String   // "2026-08-17", day resolution on purpose
        var endsOn: String

        enum CodingKeys: String, CodingKey {
            case appId = "app_id", appName = "app_name", packId = "pack_id"
            case family, weekIndex = "week_index"
            case startsOn = "starts_on", endsOn = "ends_on"
        }
    }

    struct BaselineAnswer: Codable, Equatable, Sendable {
        var questionId: String
        var text: String
        var inputMethod: String?

        enum CodingKeys: String, CodingKey {
            case questionId = "question_id", text, inputMethod = "input_method"
        }
    }

    struct Baseline: Codable, Equatable, Sendable {
        var answers: [BaselineAnswer]
    }

    struct Reach: Codable, Equatable, Sendable {
        var id: UUID
        var at: Date
        var intercepted: Bool
        var reflection: String?
        var inputMethod: String?

        enum CodingKeys: String, CodingKey {
            case id, at, intercepted, inputMethod = "input_method", reflection
        }
    }

    struct Clusters: Codable, Equatable, Sendable {
        /// Keyed by reach id, as its lowercase uuid STRING — a `[UUID:]`
        /// dictionary would encode as an alternating array under `Codable`
        /// (non-string keys do), which is not the schema's object shape.
        /// `ClusterID` decoding rejects unknown ids for the whole batch —
        /// the enum-only rule, enforced by the type.
        var assignments: [String: ClusterID]

        func cluster(for id: UUID) -> ClusterID? {
            assignments[id.uuidString.lowercased()]
        }
    }

    struct Pile: Codable, Equatable, Sendable {
        var id: String
        var parentClusterId: ClusterID
        /// MUST be a verbatim fragment of a member reflection (0081); the
        /// device validates and a failing pile dissolves into its parent.
        var name: String
        var reflectionIds: [UUID]

        enum CodingKeys: String, CodingKey {
            case id, parentClusterId = "parent_cluster_id", name
            case reflectionIds = "reflection_ids"
        }
    }

    struct Quotes: Codable, Equatable, Sendable {
        /// ≤3, ranked. The share-card title is the USER'S pick from these
        /// (gate D3) — never generated, never curated.
        var top: [UUID]?
        var perCluster: [String: [UUID]]?

        enum CodingKeys: String, CodingKey {
            case top, perCluster = "per_cluster"
        }
    }

    enum SortVerdict: String, Codable, Equatable, Sendable {
        case more, less, same
    }

    struct Sort: Codable, Equatable, Sendable {
        /// Keyed by pile id, or bare cluster id for the pre-grouped tail.
        var outcomes: [String: SortVerdict]
    }

    enum DetectorID: String, Codable, CaseIterable, Sendable {
        // D2: no turnback_cluster, deliberately.
        case spikeDay = "spike_day"
        case quietDay = "quiet_day"
        case lateNight = "late_night"
        case clusterDominates = "cluster_dominates"
        case reasonsCollapsing = "reasons_collapsing"
        case clusterHourLink = "cluster_hour_link"
    }

    enum DoorID: String, Codable, CaseIterable, Sendable {
        case sharperQuestion = "sharper_question"
        case windowHandoff = "window_handoff"
        case skipMirrorProtection = "skip_mirror_protection"
        case noChangeKeepWatching = "no_change_keep_watching"
    }

    struct AnomalyAnswer: Codable, Equatable, Sendable {
        var detectorId: DetectorID
        /// Printed verbatim, never paraphrased (0078 voice rules).
        var text: String

        enum CodingKeys: String, CodingKey {
            case detectorId = "detector_id", text
        }
    }

    struct Intention: Codable, Equatable, Sendable {
        var text: String
        /// The door that seeded it, when one did; delta checks the number.
        var doorId: DoorID?

        enum CodingKeys: String, CodingKey {
            case text, doorId = "door_id"
        }
    }

    struct Closing: Codable, Equatable, Sendable {
        var anomalyAnswers: [AnomalyAnswer]?
        var intention: Intention?
        var shareCardQuoteId: UUID?

        enum CodingKeys: String, CodingKey {
            case anomalyAnswers = "anomaly_answers", intention
            case shareCardQuoteId = "share_card_quote_id"
        }
    }

    var schema: Int
    var study: Study
    var baseline: Baseline?
    var reaches: [Reach]
    var clusters: Clusters?
    var piles: [Pile]?
    var quotes: Quotes?
    var sort: Sort?
    var closing: Closing?

    /// Reaches with words: the denominator for reasons, quotes, and piles.
    var loggedReaches: [Reach] { reaches.filter { $0.reflection != nil } }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        let iso = ISO8601DateFormatter()
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            guard let date = iso.date(from: s) else {
                throw DecodingError.dataCorrupted(.init(
                    codingPath: decoder.codingPath,
                    debugDescription: "not an ISO-8601 date-time: \(s)"))
            }
            return date
        }
        return d
    }
}

// MARK: - Desk answers (wire)

/// The desk's answers to the section questions (0080 finding 3): ids into
/// data the device already holds, never text. Mirrors
/// `server/src/contracts/study.ts`; one invalid element rejects that answer.
enum StudyDeskAnswer {
    struct Classify: Codable, Equatable, Sendable {
        struct Assignment: Codable, Equatable, Sendable {
            var reflectionId: UUID
            var clusterId: ClusterID

            enum CodingKeys: String, CodingKey {
                case reflectionId = "reflection_id", clusterId = "cluster_id"
            }
        }
        var assignments: [Assignment]
    }

    struct Piles: Codable, Equatable, Sendable {
        var piles: [WeekInstance.Pile]
    }

    struct Quotes: Codable, Equatable, Sendable {
        var top: [UUID]
        var perCluster: [String: [UUID]]

        enum CodingKeys: String, CodingKey {
            case top, perCluster = "per_cluster"
        }
    }
}

// MARK: - Study scope (the seam predicate, 0082)

/// What an interception seam asks before anything else in v2 — the
/// generalization of 0076's `Target.isTracked` check. Three of the four
/// answers are record-nothing pass-throughs; only `.active` may reach
/// `InterceptionGate.decide`. This is deliberately NOT a `SilentOpen` case:
/// outside a study nothing is recorded at all (0076 semantics, not 0054's
/// paused-reach semantics).
enum StudyScope: Equatable, Sendable {
    /// No study exists — browse mode. Pass through, record nothing.
    case noStudy
    /// A study is live, but for a different app. Pass through, record nothing.
    case otherApp
    /// This app's study ended; its automation fires forever (the app cannot
    /// remove it). Pass through, record nothing; the study-complete card
    /// inside the app is the only mention (0082 finding 2).
    case ended
    /// The one scope that logs.
    case active
}

/// The single-active-study store contract (WP2 implements it). Single-active
/// is enforced HERE, in code — never as a uniqueness constraint (0065: no
/// `@Attribute(.unique)`, ever).
@MainActor
protocol StudyStoring {
    /// The one study allowed to be live, if any.
    var hasActiveStudy: Bool { get }
    /// The seam predicate: called by every interception seam before the gate.
    func scope(forTarget targetId: UUID, at date: Date) -> StudyScope
}

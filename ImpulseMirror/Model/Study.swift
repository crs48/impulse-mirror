import Foundation
import SwiftData

/// One purchased week of mirroring one app (0079/0080/0082) — the v2 product.
/// A study scopes everything: outside one, no seam logs anything (0082's
/// study-only decision), and `StudyStore` is the single reader that turns
/// these rows into that answer.
///
/// Sync-readiness (0065) applies from day one of the fresh lineage: no
/// `@Attribute(.unique)` — one-study-at-a-time is enforced in `StudyStore`
/// code, never as a constraint — every attribute optional or defaulted, every
/// relationship optional with an inverse, and the user's words (which live on
/// the surveys, not here) cloud-encrypted like `Reach.reflection`.
///
/// State lives IN THIS ROW, not in UserDefaults — deliberately (0080: no new
/// per-device latches; a study is exactly the kind of thing that should
/// someday sync). Lifecycle transitions are WP5's; this model only names the
/// vocabulary.
@Model
final class Study {
    var id: UUID = UUID()
    /// The one app this study watches. Optional with an inverse
    /// (`Target.studies`) per 0065; a study with no target is not a state any
    /// writer produces, but the schema must allow it for CloudKit.
    var target: Target?
    /// The resolved pack (family + overlay) this study runs under — e.g.
    /// "instagram" falling back to "social_feed". Pack ids are frozen,
    /// append-only vocabulary (0078).
    var packId: String = ""
    /// The StoreKit transaction that bought this week (0079's ledger
    /// handshake). Nil only for rows minted outside a purchase — the App
    /// Review demo study (gate D4) and tests.
    var purchaseTxnId: String?
    /// Day 0, set when the study actually begins (automation verified — 0082's
    /// `configured → active`). Nil while purchased-but-not-started.
    var startsAt: Date?
    /// End of day 7. The seam predicate is half-open over
    /// `startsAt ..< endsAt` — see `covers(_:)`.
    var endsAt: Date?
    /// `StudyState` raw value. Stored as a string for the same reason
    /// `Reach.surface` is (0054): a typed stored field is a needless
    /// migration; writers go through the enum, readers through `stateKind`.
    var state: String = StudyState.purchased.rawValue
    /// 1 for the first study of this app, 2+ for repeats — the delta section's
    /// only v2 obligation (0080).
    var weekIndex: Int = 1
    /// When the row was minted. "Newest live row wins" (`StudyStore`) keys on
    /// this, so it also serves as the tiebreak if a bug ever leaves two live
    /// rows.
    var createdAt: Date = Date()

    /// The baseline, answered in the funnel BEFORE purchase (0082 finding 3) —
    /// so an `EntrySurvey` row can exist unattached and is adopted when the
    /// study starts. One per study.
    @Relationship(deleteRule: .cascade, inverse: \EntrySurvey.study)
    var entrySurvey: EntrySurvey?

    /// The closing flow's record (sort, anomaly answers, intention). One per
    /// study, written at `closingDue`.
    @Relationship(deleteRule: .cascade, inverse: \ClosingSurvey.study)
    var closingSurvey: ClosingSurvey?

    init(target: Target? = nil,
         packId: String,
         purchaseTxnId: String? = nil,
         startsAt: Date? = nil,
         endsAt: Date? = nil,
         state: StudyState = .purchased,
         weekIndex: Int = 1) {
        self.id = UUID()
        self.target = target
        self.packId = packId
        self.purchaseTxnId = purchaseTxnId
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.state = state.rawValue
        self.weekIndex = weekIndex
        self.createdAt = Date()
    }

    /// The typed state, when the stored string is a known one — the
    /// `Reach.surfaceKind` pattern. Optional so an unknown string (a future
    /// build's vocabulary) degrades rather than traps.
    var stateKind: StudyState? { StudyState(rawValue: state) }

    /// Is `date` inside this study's watched week? Half-open on purpose,
    /// mirroring `TrackingPeriod.covers`: the instant the week ends belongs to
    /// nobody, so day 7's boundary cannot be both watched and passed-through.
    /// A study with no window yet (nil dates) covers nothing — before day 0
    /// there is no logging either (0082).
    func covers(_ date: Date) -> Bool {
        guard let startsAt, let endsAt else { return false }
        return date >= startsAt && date < endsAt
    }
}

/// The study lifecycle vocabulary (0082's two-mode state machine). WP5 owns
/// the transitions and their resume-from-death discipline; WP2 defines only
/// the names and which of them mean "a study is live" — because single-active
/// enforcement and the seam predicate both key on that set.
enum StudyState: String, CaseIterable {
    /// Paid; credit provisioned; automation not yet verified. Live from the
    /// first instant so a $14.99 credit can never be shadowed by a second
    /// purchase (0082 finding 3's resume states).
    case purchased
    /// Automation verified (or step 5 skipped for a repeat); awaiting day 0.
    case configured
    /// Day 0–7: the one state in which the mirror intercepts.
    case active
    /// Day 7 passed; closing survey pending. The window is over, so seam
    /// fires already answer `.ended` — but the study still blocks a new one.
    case closingDue
    /// Report generated and archived; the study no longer blocks a new one.
    case reportReady
    case archived

    /// The states that make `StudyStore.hasActiveStudy` true: everything from
    /// purchase until the closing survey resolves. `reportReady`/`archived`
    /// are history.
    static let live: [StudyState] = [.purchased, .configured, .active, .closingDue]

    var isLive: Bool { Self.live.contains(self) }
}

/// The baseline survey (0082 screens 1f/1g): three pack-authored free-text
/// questions, answered speak-or-type in the funnel, before purchase. The
/// report's `answers_echo` section reads the week against these — which is
/// why every answer is cloud-encrypted exactly like `Reach.reflection`
/// (0065): they are the user's own words.
///
/// Flat three-slot shape rather than a child-row-per-answer: the pack
/// contract fixes the question count at three (0078 frozen structure), so the
/// flat shape is the honest one, and it keeps the whole survey a single row.
@Model
final class EntrySurvey {
    var id: UUID = UUID()
    /// Nil while the funnel holds answers for a study not yet purchased
    /// (0082: baseline before money — answers are kept for people who never
    /// buy, and adopted by the study when it starts).
    var study: Study?
    var createdAt: Date = Date()

    /// Pack question ids (`WeekInstance.BaselineAnswer.questionId`), so the
    /// renderer can echo the question the answer belonged to.
    var questionId1: String?
    var questionId2: String?
    var questionId3: String?

    @Attribute(.allowsCloudEncryption) var answer1: String?
    @Attribute(.allowsCloudEncryption) var answer2: String?
    @Attribute(.allowsCloudEncryption) var answer3: String?

    /// `InputMethod` raw values, one per answer — same vocabulary and same
    /// consequence as `Reach.inputMethod` (0071): `buttons` is never quoted
    /// back as the user's own words.
    var inputMethod1: String?
    var inputMethod2: String?
    var inputMethod3: String?

    init(study: Study? = nil,
         questionId1: String? = nil, answer1: String? = nil, inputMethod1: String? = nil,
         questionId2: String? = nil, answer2: String? = nil, inputMethod2: String? = nil,
         questionId3: String? = nil, answer3: String? = nil, inputMethod3: String? = nil) {
        self.id = UUID()
        self.study = study
        self.createdAt = Date()
        self.questionId1 = questionId1
        self.answer1 = answer1
        self.inputMethod1 = inputMethod1
        self.questionId2 = questionId2
        self.answer2 = answer2
        self.inputMethod2 = inputMethod2
        self.questionId3 = questionId3
        self.answer3 = answer3
        self.inputMethod3 = inputMethod3
    }

    /// The renderer-facing shape (the frozen WP0 contract). Skips empty
    /// slots: an unanswered question is absent, not an empty string.
    var baselineAnswers: [WeekInstance.BaselineAnswer] {
        [(questionId1, answer1, inputMethod1),
         (questionId2, answer2, inputMethod2),
         (questionId3, answer3, inputMethod3)].compactMap { question, answer, method in
            guard let question, let answer, !answer.isEmpty else { return nil }
            return WeekInstance.BaselineAnswer(questionId: question, text: answer,
                                               inputMethod: method)
        }
    }
}

/// The closing flow's record (0081 boards 2a–2d): the reason sort's verdicts,
/// the ≤3 anomaly answers (verbatim), the intention, and the share-card quote
/// pick (gate D3 — the user's pick, never generated).
///
/// The two structured payloads are stored as JSON strings in the frozen
/// contract shapes (`WeekInstance.Sort.outcomes` / `[WeekInstance.AnomalyAnswer]`)
/// rather than as child rows: they are written once, whole, at closing time,
/// and read once, whole, at render time — a document, not live rows. Both are
/// cloud-encrypted along with the intention: anomaly answers are the user's
/// verbatim words, and the sort's pile keys can echo pile names, which are
/// verbatim fragments (0081). Encryption can never be added after a field
/// reaches a deployed CloudKit schema, so it is declared now (0065).
@Model
final class ClosingSurvey {
    var id: UUID = UUID()
    var study: Study?
    var createdAt: Date = Date()

    /// JSON: `{pile-or-cluster-id: "more" | "less" | "same"}` —
    /// `WeekInstance.Sort.outcomes`. Use `sortOutcomes` to read/write.
    @Attribute(.allowsCloudEncryption) var sortOutcomesJSON: String?
    /// JSON: `[{detector_id, text}]` — `[WeekInstance.AnomalyAnswer]`, the
    /// text printed verbatim in the report. Use `anomalyAnswers`.
    @Attribute(.allowsCloudEncryption) var anomalyAnswersJSON: String?
    /// The user's intention for next time, free text.
    @Attribute(.allowsCloudEncryption) var intention: String?
    /// The door that seeded the intention (`WeekInstance.DoorID` raw), when
    /// one did — delta (week 2+) checks the number against it.
    var intentionDoorId: String?
    /// The reach whose words the user picked as the share-card title (D3).
    var shareCardQuoteId: UUID?

    init(study: Study? = nil,
         sortOutcomes: [String: WeekInstance.SortVerdict]? = nil,
         anomalyAnswers: [WeekInstance.AnomalyAnswer]? = nil,
         intention: String? = nil,
         intentionDoorId: String? = nil,
         shareCardQuoteId: UUID? = nil) {
        self.id = UUID()
        self.study = study
        self.createdAt = Date()
        self.sortOutcomesJSON = Self.encode(sortOutcomes)
        self.anomalyAnswersJSON = Self.encode(anomalyAnswers)
        self.intention = intention
        self.intentionDoorId = intentionDoorId
        self.shareCardQuoteId = shareCardQuoteId
    }

    /// Typed access to the stored JSON, in the frozen contract shape. A
    /// stored string this build cannot decode reads as nil — degrade, not
    /// trap (the `surfaceKind` rule).
    var sortOutcomes: [String: WeekInstance.SortVerdict]? {
        get { Self.decode(sortOutcomesJSON) }
        set { sortOutcomesJSON = Self.encode(newValue) }
    }

    var anomalyAnswers: [WeekInstance.AnomalyAnswer]? {
        get { Self.decode(anomalyAnswersJSON) }
        set { anomalyAnswersJSON = Self.encode(newValue) }
    }

    var intentionDoor: WeekInstance.DoorID? {
        get { intentionDoorId.flatMap(WeekInstance.DoorID.init(rawValue:)) }
        set { intentionDoorId = newValue?.rawValue }
    }

    private static func encode(_ value: (some Encodable)?) -> String? {
        guard let value else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]   // deterministic, diffable
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func decode<T: Decodable>(_ json: String?) -> T? {
        guard let data = json?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

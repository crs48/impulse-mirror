import Foundation
import SwiftData

/// The study layer's one reader and gatekeeper (0082 finding 1, 0083 WP2):
/// which study is live, whether a seam fire is inside one, and the
/// code-enforced one-study-at-a-time rule. Implements `StudyStoring` — the
/// frozen WP0 contract in `Review/Study/Contracts.swift`.
///
/// **Single-active is enforced HERE, in code — never as a uniqueness
/// constraint** (0065: no `@Attribute(.unique)`, ever; CloudKit refuses the
/// whole schema). `activeStudy` answers "the newest live-state row" so that
/// even a bug that leaves two live rows degrades to a deterministic winner
/// instead of an ambiguous store; `start` refuses to mint a second live row
/// at all. Lifecycle *transitions* (purchased → configured → active → …) live
/// here too since WP5 — each one persists immediately (`ctx.save()` inside the
/// method, never deferred to a caller), which is what makes every step of the
/// state machine survive force-quit: the row IS the resume point (0079
/// finding 3, 0082 finding 3).
///
/// Like `TargetStore`, reads the shared `AppDatabase` container so the App
/// Intent, the deep-link router, and the Mac observer see one truth; the
/// injectable context exists for tests only.
@MainActor
final class StudyStore: StudyStoring {
    static let shared = StudyStore()

    private let injected: ModelContext?
    /// Internal, not private, so the survey/closing store surface (WP6) can
    /// live in extension FILES (`Survey/StudyStore+Baseline.swift`,
    /// `Closing/StudyStore+Closing.swift`) instead of growing this one — the
    /// file WP5 is amending in parallel. The store API remains the only
    /// writer of study models; reaching for this context outside a
    /// `StudyStore` extension is a review flag.
    var ctx: ModelContext { injected ?? AppDatabase.shared.context }

    /// Production uses `shared`; tests inject an in-memory context.
    init(context: ModelContext? = nil) {
        self.injected = context
    }

    // MARK: - StudyStoring (the frozen contract)

    var hasActiveStudy: Bool { activeStudy != nil }

    /// The one study allowed to be live, if any: the newest row whose state is
    /// in `StudyState.live`. Newest by `createdAt` — the deterministic winner
    /// if a bug ever leaves two live rows (see the header).
    var activeStudy: Study? {
        let live = StudyState.live.map(\.rawValue)
        var descriptor = FetchDescriptor<Study>(
            predicate: #Predicate { live.contains($0.state) },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? ctx.fetch(descriptor).first
    }

    /// The seam predicate (0082 finding 1): what every interception seam asks
    /// before anything else. Three of the four answers are record-nothing
    /// pass-throughs; only `.active` may reach `InterceptionGate.decide`.
    func scope(forTarget targetId: UUID, at date: Date) -> StudyScope {
        guard let study = activeStudy else { return .noStudy }
        guard study.target?.id == targetId else { return .otherApp }
        guard study.covers(date) else { return .ended }
        return .active
    }

    // MARK: - Starting a study (single-active, code-enforced)

    enum StartRefusal: Error, Equatable {
        /// A live study already exists; one at a time (0082). The UI makes
        /// this unreachable anyway — the only "start" door lives on the
        /// no-study home — but the store is the enforcement, not the UI.
        case activeStudyExists
    }

    /// Mint a study for `target`. Refuses while any live study exists —
    /// THE single-active rule. The new row starts `purchased` with no window;
    /// WP5's lifecycle moves it forward.
    @discardableResult
    func start(target: Target, packId: String, purchaseTxnId: String? = nil,
               weekIndex: Int = 1) throws -> Study {
        guard !hasActiveStudy else { throw StartRefusal.activeStudyExists }
        // Insert first, wire the relationship after — the frozen-schema
        // seeding rule from MigrationTests, followed here for uniformity even
        // though live models never showed the ambiguity.
        let study = Study(packId: packId, purchaseTxnId: purchaseTxnId,
                          weekIndex: weekIndex)
        ctx.insert(study)
        study.target = target
        try ctx.save()
        return study
    }

    // MARK: - Lifecycle transitions (0083 WP5)

    /// A transition asked of a study that is not in the state it must leave
    /// from. Carries both sides so the refusal is diagnosable from a log line.
    enum TransitionRefusal: Error, Equatable {
        case wrongState(expected: StudyState, actual: String)
    }

    private func require(_ study: Study, in expected: StudyState) throws {
        guard study.stateKind == expected else {
            throw TransitionRefusal.wrongState(expected: expected,
                                               actual: study.state)
        }
    }

    /// purchased → configured: the automation is verified (0082 step 5;
    /// skipped-for-a-repeat still lands here — "skipped" means "already
    /// verified", not "never configured").
    func markConfigured(_ study: Study) throws {
        try require(study, in: .purchased)
        study.state = StudyState.configured.rawValue
        try ctx.save()
    }

    /// configured → active: day 0 begins, NOW (0082's resume-state edge:
    /// automation verified but killed before a confirmation screen must mean
    /// the study simply began at verification — so callers chain
    /// `markConfigured` + `begin` and no state exists in which a paid week
    /// waits on a tap).
    ///
    /// The window is day-aligned: `startsAt` is the local midnight starting
    /// `now`'s day (all of day 0 counts, including the reach that triggered
    /// setup), `endsAt` seven days later — the half-open instant after day 6,
    /// so day 7's first moment is already `.ended` (the `covers` rule).
    func begin(_ study: Study, now: Date = Date(),
               calendar: Calendar = .current) throws {
        try require(study, in: .configured)
        let day0 = calendar.startOfDay(for: now)
        study.startsAt = day0
        study.endsAt = calendar.date(byAdding: .day, value: 7, to: day0)
            ?? day0.addingTimeInterval(7 * 86_400)
        study.state = StudyState.active.rawValue
        try ctx.save()
    }

    /// active → closingDue, for any study whose window has closed. Called by
    /// every wake (WeeklyReviewWake) rather than armed as its own timer: the
    /// wake sources are already the app's "time passed" redundancy, and a
    /// study that crosses day 7 while the phone sits in a drawer is closed by
    /// whichever wake fires first. Returns the study it closed, if any.
    @discardableResult
    func markClosingDueIfEnded(now: Date = Date()) -> Study? {
        guard let study = activeStudy,
              study.stateKind == .active,
              let endsAt = study.endsAt, now >= endsAt
        else { return nil }
        study.state = StudyState.closingDue.rawValue
        try? ctx.save()
        return study
    }

    /// closingDue → reportReady: the report is ON DISK (the caller's burden —
    /// `StudyReportStore.save` throws precisely so this is never reached over
    /// a report that failed to write). The study stops blocking the next one.
    func markReportReady(_ study: Study) throws {
        try require(study, in: .closingDue)
        study.state = StudyState.reportReady.rawValue
        try ctx.save()
    }

    /// reportReady → archived: the report has been seen; the study is history
    /// (WP9's surface calls this).
    func archive(_ study: Study) throws {
        try require(study, in: .reportReady)
        study.state = StudyState.archived.rawValue
        try ctx.save()
    }

    // MARK: - The seam rule (0082, unconditional since 0083 WP9)

    /// The one question every interception seam asks before anything else —
    /// `ReflectBeforeOpeningIntent`, `DeepLinkRouter.handle`, and
    /// `MacActivationObserver.handleActivation`. Study-only semantics,
    /// unconditionally (0082): only a fire for the active study's app, inside
    /// its watched week, is admitted. Every other answer — no study, another
    /// app, an ended or not-yet-begun week — means the seam returns having
    /// shown and recorded NOTHING: no `Reach`, no counter, no gate call.
    /// 0076's removed-app shape, deliberately not a `SilentOpen` case,
    /// because outside a study nothing may be counted at all.
    ///
    /// WP2's transitional legacy fallthrough ("no Study row ever → the old
    /// multi-mirror behavior") is GONE, and so is the seams' 0076 `isTracked`
    /// check it used to precede — both died with the multi-mirror home
    /// (0083 WP9). The active study's row is the whole authority now.
    func seamAdmits(targetId: UUID, at date: Date = Date()) -> Bool {
        scope(forTarget: targetId, at: date) == .active
    }

    /// The verified-fire entry into the week (0082 finding 3): the studied
    /// app's automation firing while its study still awaits setup IS the
    /// verification, and day 0 begins at verification — never behind a
    /// confirmation tap, so no state exists in which a paid week waits on
    /// one. Chains `markConfigured` + `begin`; called by the App Intent seam
    /// (the automation transport) before it consults `scope`, so the very
    /// fire that proves the automation also opens the window it records into.
    /// A no-op for any state past `configured`.
    func beginAtVerificationIfAwaited(targetId: UUID, now: Date = Date()) {
        guard let study = activeStudy,
              study.target?.id == targetId,
              study.stateKind == .purchased || study.stateKind == .configured
        else { return }
        if study.stateKind == .purchased { try? markConfigured(study) }
        try? begin(study, now: now)
    }
}

// MARK: - Purchase history (0083 Wave 1 retro: the PersistedStudyCount swap)

/// Tier selection reads the store now — a `Study` row is the durable,
/// someday-syncable record of "this device has had a study" (0065), which is
/// what the deleted `PersistedStudyCount` UserDefaults latch stood in for.
///
/// Two sources, in order of authority:
/// - **A study row minted by a purchase** (`purchaseTxnId != nil`). Rows
///   without one — the App Review demo study (D4), test seeds — deliberately
///   do NOT flip the tier: a device that has only ever seen the demo has
///   never been sold anything, and showing it the $9.99 repeat card would
///   misprice its first real study.
/// - **A vaulted credit** (`StudyCreditVault`), covering the crash window
///   between `finish()` and the funnel minting the row: the credit is written
///   before the transaction finishes, so "paid but not yet started" still
///   answers repeat.
extension StudyStore: StudyPurchaseHistory {
    var hasEverProvisionedStudy: Bool {
        let purchased = (try? ctx.fetchCount(FetchDescriptor<Study>(
            predicate: #Predicate { $0.purchaseTxnId != nil }))) ?? 0
        return purchased > 0 || StudyCreditVault.current() != nil
    }

    /// Nothing to count: the durable record is the vaulted credit (written by
    /// the purchase wiring between provision and `finish()`) plus the `Study`
    /// row the funnel mints via `start`. The hook survives for histories that
    /// must observe the settle (test spies do).
    func recordProvisionedStudy() {}
}

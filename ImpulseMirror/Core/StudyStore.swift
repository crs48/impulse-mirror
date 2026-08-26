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
/// at all. Lifecycle *transitions* (purchased → configured → active → …) are
/// WP5's; this store only reads state and mints rows.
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

    // MARK: - The transitional seam rule (0083 WP2 — Wave 3 deletes this)

    /// **TRANSITIONAL.** The one question a seam asks before the 0076
    /// `isTracked` check, wrapping the study-scope predicate in the
    /// compatibility rule that keeps `main` shippable mid-pivot (0083 WP2):
    ///
    /// - **While the store holds no `Study` row at all** (every install until
    ///   the first purchase ships), answer `true` for everything — the seam
    ///   falls through to today's legacy behavior unchanged, and mirrors keep
    ///   logging exactly as they did before this predicate existed.
    /// - **The moment any study exists**, study-only semantics apply (0082):
    ///   only `.active` admits; `.noStudy`/`.otherApp`/`.ended` mean the seam
    ///   returns having shown and recorded NOTHING — 0076's removed-app
    ///   shape, deliberately not a `SilentOpen` case, because outside a study
    ///   nothing may be counted at all.
    ///
    /// "Has no Study row" is a live fetch, not a latch (0065: no new
    /// UserDefaults latches — study state lives in the Study row). Nothing in
    /// the app deletes Study rows, so "contains none now" and "never
    /// contained any" are the same fact; if a delete path ever appears, this
    /// equivalence is the first thing to revisit.
    ///
    /// **Wave 3 (WP9) removes the fallthrough**: the seams then consult
    /// `scope(forTarget:at:)` directly and the legacy `isTracked` check dies
    /// with the multi-mirror home. Callers: `ReflectBeforeOpeningIntent`,
    /// `DeepLinkRouter.handle`, `MacActivationObserver.handleActivation`.
    func seamAdmits(targetId: UUID, at date: Date = Date()) -> Bool {
        guard containsAnyStudy else { return true }   // legacy fallthrough
        return scope(forTarget: targetId, at: date) == .active
    }

    /// Has this store ever held a study? (See `seamAdmits` for why "ever" and
    /// "now" coincide.)
    var containsAnyStudy: Bool {
        ((try? ctx.fetchCount(FetchDescriptor<Study>())) ?? 0) > 0
    }
}

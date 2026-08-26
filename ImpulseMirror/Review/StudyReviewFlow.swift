import Foundation
import SwiftData

/// The study half of the wake (0083 WP5, resequenced by Wave 3.5) — called
/// from `WeeklyReviewWake.run` and NOWHERE else, so the one-sequence rule
/// holds: every wake source still goes through the single provision →
/// generate → receipt → arm ritual, and this is a step inside it, not a
/// fourth copy of it.
///
/// Two phases, because the closing UI NEEDS the desk's output (the pile sort
/// sorts the desk's pile proposals; D3 picks from its top quotes), so the one
/// desk call must land BEFORE the closing flow runs, not after it:
///
/// - **Phase A (prepare), at `closingDue`, before the closing UI**: assemble
///   the `WeekInstance` without closing data, ask the desk the section
///   questions (`/v1/study/generate`) with the vaulted study credit — ONE
///   call, breaker-bounded, only when there is a credit and at least one
///   logged reflection to ask about — validate the answers against the
///   frozen contracts, merge the classify assignments into `Reach.clusterId`,
///   and persist the validated pile proposals + quote picks durably through
///   `StudyProposalsStore`. Idempotent: proposals on disk mean phase A
///   already happened, and no wake ever makes a second call.
/// - **Phase B (finalize), once the closing flow is complete** (a
///   `ClosingSurvey` row exists; WP6 owns the UI that writes one): NO desk
///   call — re-assemble the week (the rows carry the cluster ids), apply the
///   persisted proposals, render, lint, write the report JSON through
///   `StudyReportStore`, transition `closingDue → reportReady`, and owe the
///   desk a receipt. Runs with or without proposals: a degraded week (dead
///   credit, no credit, nothing to ask) still finishes.
///
/// A single wake runs both phases back-to-back when the closing is already
/// complete, so the end-to-end shape — one desk call, one report, one
/// receipt — is unchanged from the single-pass flow.
///
/// ## Failure posture, edge by edge
///
/// - **Transport fault / desk down** (phase A): counted against
///   `ProviderBreaker`, nothing persisted, nothing transitions, the next wake
///   retries while still `closingDue` — the weekly review's "late is fine,
///   missing is not" shape. There is no deadline: a paid report is never
///   abandoned, and the wake cadence plus the breaker bound the cost. The
///   closing UI meanwhile proceeds degraded (no proposals → the sort and
///   quote-pick steps self-skip).
/// - **Credit refused or exhausted** (`.missingKey`): no answers are ever
///   coming from this credit, so phase A latches an EMPTY proposals record —
///   the closing proceeds degraded, phase B renders WITHOUT the AI sections,
///   and no wake presents the dead credential twice.
/// - **No credit at all** (demo study, test rows): no call, nothing latched
///   (there is nothing to be idempotent about) — phase B renders without AI.
/// - **Hostile or malformed answers**: dropped individually at validation;
///   whatever survived is persisted and renders.
/// - **Proposals write fails**: phase A did not happen — nothing latched, the
///   next wake re-asks (0051: never settle over an artifact not on disk).
/// - **Report write fails**: nothing transitions; the next wake re-finalizes
///   from the same persisted proposals (0051 again).
/// - **Lint violations**: recorded (`FailureLog`) and the report still
///   ships. Template text is pinned lint-clean by the golden and lint suites,
///   so a live violation can only come from the user's own verbatim words —
///   which the voice rules exist to protect, not to censor. (Interpretation
///   flagged in the WP5 report.)
@MainActor
enum StudyReviewFlow {

    /// One wake's study step: phase A when proposals are owed, phase B when
    /// the closing is complete — both, in order, when one wake finds both
    /// owed. Returns the stored report when this call wrote one; nil covers
    /// "nothing due", "prepared but the closing is not done", and "retry
    /// later".
    @discardableResult
    static func run(ctx: ModelContext,
                    now: Date = Date(),
                    session: URLSession = .shared,
                    reports: StudyReportStore,
                    proposals: StudyProposalsStore,
                    packs: StudyPackLibrary?,
                    credit: (Study) -> String?,
                    defaults: UserDefaults = .standard) async -> StoredStudyReport? {
        let store = StudyStore(context: ctx)

        // Day 7 crossed while nobody was looking: whichever wake fires first
        // closes the window. Independent of the closing survey — the state
        // must move even when the user has not sorted yet.
        store.markClosingDueIfEnded(now: now)

        guard let study = store.activeStudy,
              study.stateKind == .closingDue
        else { return nil }

        guard let packs else {
            // No pack library at all — a build problem, not a user state.
            FailureLog.shared.record(.reviewFetchThrew, detail: "study packs missing")
            return nil
        }
        guard let templates = try? packs.templates() else {
            FailureLog.shared.record(.reviewFetchThrew, detail: "study templates missing")
            return nil
        }

        let appName = study.target?.displayName ?? "this app"
        // A pack that will not resolve is OUR bug; the report is still owed.
        // Family degrades to social_feed (the renderer reads it for nothing
        // load-bearing) and the sharper doors simply do not fire.
        let pack = try? packs.resolvePack(id: study.packId, appName: appName)
        if pack == nil {
            FailureLog.shared.record(.reviewFetchThrew,
                                     detail: "study pack unresolved")
        }

        // ---- Phase A: prepare (idempotent — proposals on disk skip it) ----
        if proposals.proposals(for: study.id) == nil {
            let prepared = await prepare(study: study, pack: pack,
                                         appName: appName, ctx: ctx,
                                         session: session,
                                         proposals: proposals, credit: credit)
            guard prepared else { return nil }  // retryable — the next wake re-asks
        }

        // ---- Phase B: finalize, only once the closing flow is complete ----
        guard let closing = study.closingSurvey else { return nil }
        return finalize(study: study, pack: pack, appName: appName,
                        closing: closing, ctx: ctx, reports: reports,
                        proposals: proposals, templates: templates,
                        defaults: defaults)
    }

    // MARK: - Phase A (prepare): the one desk call, ahead of the closing UI

    /// Ask, validate, merge cluster ids into the rows, persist the proposals.
    /// Returns false ONLY for the retryable outcomes (transport fault, open
    /// breaker, failed write) — nothing was persisted and the next wake
    /// re-asks. true covers "persisted", "no credit", "nothing to ask", and
    /// "credit permanently dead" (an empty record latched so the dead
    /// credential is never presented twice).
    private static func prepare(study: Study,
                                pack: StudyPack?,
                                appName: String,
                                ctx: ModelContext,
                                session: URLSession,
                                proposals: StudyProposalsStore,
                                credit: (Study) -> String?) async -> Bool {
        // No credit (demo study, test rows): no answers are coming, ever, and
        // no call was made — nothing to latch.
        guard let creditString = credit(study) else { return true }

        let rows = reaches(for: study, ctx: ctx)
        var week = assemble(study: study, pack: pack, appName: appName,
                            rows: rows, closing: study.closingSurvey)
        let request = questionRequest(week: week)
        // A week with nothing to ask about needs no desk and no latch.
        guard !request.questions.isEmpty else { return true }
        guard !ProviderBreaker.isOpen else { return false }

        var answers: [StudyDeskClient.Answer] = []
        do {
            answers = try await StudyDeskClient.generate(
                credit: creditString, request: request, session: session)
            ProviderBreaker.recordSuccess()
        } catch ReviewError.missingKey {
            // This credit will never answer (refused or exhausted). The empty
            // record below is the latch: the closing proceeds degraded and
            // the report renders without AI sections — not a week held
            // hostage to a dead credential, and not a credential re-presented
            // on every wake.
            Log.review.notice("study desk refused the credit; no AI sections are coming")
        } catch {
            let failure = (error as? ReviewError)
                ?? .upstream(status: 0, message: "study desk")
            ProviderBreaker.recordFailure(failure)
            FailureLog.shared.record(.reviewWriterThrew,
                                     detail: failure.telemetryCode)
            return false                // unsettled — the next wake retries
        }

        // ---- Validate + merge ---------------------------------------------
        let loggedIds = Set(week.loggedReaches.map { $0.id.uuidString.lowercased() })
        for answer in answers {
            switch answer {
            case .classify(let classify):
                apply(classify: classify, loggedIds: loggedIds,
                      rows: rows, ctx: ctx, week: &week)
            case .piles(let piles):
                week.piles = Array(piles.piles.prefix(24))
            case .quotes(let quotes):
                week.quotes = validated(quotes: quotes, week: week)
            }
        }

        do {
            try proposals.save(StoredStudyProposals(studyId: study.id,
                                                    generatedAt: Date(),
                                                    piles: week.piles,
                                                    quotes: week.quotes))
        } catch {
            // Not durable = did not happen: the cluster ids on the rows are
            // harmless (a re-ask re-writes the same validated values), but
            // idempotency must never latch on an answer that is not on disk.
            FailureLog.shared.record(.reviewSaveThrew, detail: "study proposals")
            return false
        }
        Log.review.info("study proposals prepared for \(week.study.endsOn, privacy: .public)")
        return true
    }

    // MARK: - Phase B (finalize): render, persist, transition — no desk call

    private static func finalize(study: Study,
                                 pack: StudyPack?,
                                 appName: String,
                                 closing: ClosingSurvey,
                                 ctx: ModelContext,
                                 reports: StudyReportStore,
                                 proposals: StudyProposalsStore,
                                 templates: StudyTemplates,
                                 defaults: UserDefaults) -> StoredStudyReport? {
        let rows = reaches(for: study, ctx: ctx)
        var week = assemble(study: study, pack: pack, appName: appName,
                            rows: rows, closing: closing)
        // The rows carry the cluster ids (phase A merged them); the proposals
        // file carries the piles and quotes. The file is deliberately NOT
        // deleted after the report lands — it is tiny, and a regeneration is
        // debuggable against the exact proposals it rendered from.
        applyProposals(proposals.proposals(for: study.id), to: &week)
        let report = StudyRenderer.render(week: week, templates: templates,
                                          sharperQuestions: pack?.sharperQuestions ?? [:])
        let violations = StudyLint.check(report)
        if !violations.isEmpty {
            // See the header: a live violation can only be the user's own
            // words. Recorded so a template regression would still be loud.
            FailureLog.shared.record(.reviewWriterThrew, detail: "study_lint")
            Log.review.notice("study report lint: \(violations.count, privacy: .public) violation(s), shipping anyway")
        }

        let stored = StoredStudyReport(studyId: study.id, generatedAt: Date(),
                                       report: report)
        do {
            try reports.save(stored)
        } catch {
            FailureLog.shared.record(.reviewSaveThrew, detail: "study report")
            return nil                  // unsettled — the next wake retries
        }
        do {
            try StudyStore(context: ctx).markReportReady(study)
        } catch {
            // The report is on disk; the row lagging is recoverable (the next
            // wake re-renders over the same file and tries again).
            FailureLog.shared.record(.dataSaveThrew, detail: "study reportReady")
            return nil
        }

        // The finish ping (0063), study edition: keyed by the study's closing
        // day so it rides the existing `/v1/receipt` vocabulary unchanged.
        ReviewReceiptOutbox.owe(week: week.study.endsOn, outcome: .produced,
                                defaults: defaults)
        Log.review.info("study report written for \(week.study.endsOn, privacy: .public)")
        return stored
    }

    // MARK: - Assembly (store rows → WeekInstance)

    /// The live week as the renderer/closing layers may know it — the one
    /// assembly path, shared between the wake above and the closing flow's
    /// host (0083 WP9: the home builds a `ClosingContext` from this at
    /// `closingDue`, BEFORE any `ClosingSurvey` exists, which is why
    /// `closing` is optional here). Pass a proposals store and the persisted
    /// pile proposals + quote picks ride along — how the closing UI gets the
    /// desk's output that phase A prepared.
    static func assembleWeek(for study: Study, ctx: ModelContext,
                             packs: StudyPackLibrary?,
                             proposals: StudyProposalsStore? = nil) -> WeekInstance {
        let appName = study.target?.displayName ?? "this app"
        let pack = try? packs?.resolvePack(id: study.packId, appName: appName)
        var week = assemble(study: study, pack: pack, appName: appName,
                            rows: reaches(for: study, ctx: ctx),
                            closing: study.closingSurvey)
        applyProposals(proposals?.proposals(for: study.id), to: &week)
        return week
    }

    /// Phase A's persisted output, applied onto an assembled week — nil (no
    /// record) applies nothing, which is the degraded week: the sort and
    /// quote-pick surfaces self-skip on the empty fields.
    private static func applyProposals(_ stored: StoredStudyProposals?,
                                       to week: inout WeekInstance) {
        guard let stored else { return }
        week.piles = stored.piles
        week.quotes = stored.quotes
    }

    /// The study's reaches, window-bounded and study-countable. The counting
    /// boundary is `MirrorStats.reaches`'s, verbatim: every row counts except
    /// a `manual`-surface one (journaling is never a reach).
    private static func reaches(for study: Study, ctx: ModelContext) -> [Reach] {
        guard let targetId = study.target?.id,
              let startsAt = study.startsAt, let endsAt = study.endsAt
        else { return [] }
        let descriptor = FetchDescriptor<Reach>(
            predicate: #Predicate {
                $0.target?.id == targetId && $0.at >= startsAt && $0.at < endsAt
            },
            sortBy: [SortDescriptor(\.at, order: .forward)])
        let rows = (try? ctx.fetch(descriptor)) ?? []
        return rows.filter { $0.surface != Surface.manual.rawValue }
    }

    /// Store rows → the renderer's input. Times are re-encoded as WALL-CLOCK
    /// UTC — the fixtures' convention, which `StudyMetrics`' file header makes
    /// a contract: "22:42Z" means 10:42 PM on the user's clock, so the local
    /// components are read out and re-built against the fixed UTC calendar.
    private static func assemble(study: Study,
                                 pack: StudyPack?,
                                 appName: String,
                                 rows: [Reach],
                                 closing: ClosingSurvey?,
                                 calendar: Calendar = .current) -> WeekInstance {
        let startsOn = study.startsAt.map { dayString($0, calendar: calendar) }
            ?? dayString(study.createdAt, calendar: calendar)
        // `endsAt` is the half-open instant AFTER day 6, so the last covered
        // day is one calendar day earlier — the fixtures' ends_on shape.
        let endsOn = study.endsAt
            .flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
            .map { dayString($0, calendar: calendar) } ?? startsOn

        let weekReaches = rows.map { row in
            WeekInstance.Reach(id: row.id,
                               at: wallClockUTC(row.at, calendar: calendar),
                               intercepted: row.intercepted,
                               reflection: row.reflection,
                               inputMethod: row.inputMethod)
        }

        // Cluster ids already on the rows (a re-render after a crash between
        // merge and report) come along; nil otherwise.
        var assignments: [String: ClusterID] = [:]
        for row in rows {
            if let raw = row.clusterId, let id = ClusterID(rawValue: raw) {
                assignments[row.id.uuidString.lowercased()] = id
            }
        }

        let target = study.target
        return WeekInstance(
            schema: 1,
            study: WeekInstance.Study(
                appId: target?.bundleIdentifier ?? target?.urlScheme ?? study.packId,
                appName: appName,
                packId: study.packId,
                family: pack?.family ?? .socialFeed,
                weekIndex: study.weekIndex,
                startsOn: startsOn,
                endsOn: endsOn),
            baseline: study.entrySurvey.map { survey in
                WeekInstance.Baseline(answers: survey.baselineAnswers)
            },
            reaches: weekReaches,
            clusters: assignments.isEmpty ? nil
                : WeekInstance.Clusters(assignments: assignments),
            piles: nil,
            quotes: nil,
            sort: closing?.sortOutcomes.map { WeekInstance.Sort(outcomes: $0) },
            closing: closing.map { survey in
                WeekInstance.Closing(
                    anomalyAnswers: survey.anomalyAnswers,
                    intention: survey.intention.map {
                        WeekInstance.Intention(text: $0, doorId: survey.intentionDoor)
                    },
                    shareCardQuoteId: survey.shareCardQuoteId)
            })
    }

    /// The section questions this week can honestly ask (0080 finding 3):
    /// classify and piles over every logged reflection, quotes over the
    /// quotable subset — buttons-method excluded BEFORE the wire (0071: the
    /// desk never even ranks what the report may not quote). A question with
    /// nothing to ask about is omitted; a request with no questions is not
    /// sent at all.
    static func questionRequest(week: WeekInstance) -> StudyDeskClient.QuestionRequest {
        let logged = week.loggedReaches.map {
            StudyDeskClient.QuestionRequest.reflection(id: $0.id,
                                                       text: $0.reflection ?? "")
        }
        let quotable = week.loggedReaches
            .filter { $0.inputMethod != "buttons" }
            .map {
                StudyDeskClient.QuestionRequest.reflection(id: $0.id,
                                                           text: $0.reflection ?? "")
            }
        var questions: [StudyDeskClient.QuestionRequest.Question] = []
        if !logged.isEmpty {
            questions.append(.init(kind: "classify", reflections: logged))
            questions.append(.init(kind: "piles", reflections: logged))
        }
        if !quotable.isEmpty {
            questions.append(.init(kind: "quotes", reflections: quotable))
        }
        return StudyDeskClient.QuestionRequest(
            family: week.study.family.rawValue, questions: questions)
    }

    // MARK: - Answer application

    /// Merge validated cluster assignments into `Reach.clusterId` (0080
    /// finding 2: written once, at classification time, through `ClusterID`
    /// validation — which the decode already performed; an unknown id never
    /// got this far). Assignments for ids outside this week's logged set are
    /// dropped individually.
    private static func apply(classify: StudyDeskAnswer.Classify,
                              loggedIds: Set<String>,
                              rows: [Reach],
                              ctx: ModelContext,
                              week: inout WeekInstance) {
        let byId = Dictionary(uniqueKeysWithValues:
            rows.map { ($0.id.uuidString.lowercased(), $0) })
        var assignments = week.clusters?.assignments ?? [:]
        for assignment in classify.assignments {
            let key = assignment.reflectionId.uuidString.lowercased()
            guard loggedIds.contains(key) else { continue }
            assignments[key] = assignment.clusterId
            byId[key]?.clusterId = assignment.clusterId.rawValue
        }
        try? ctx.save()
        week.clusters = assignments.isEmpty ? nil
            : WeekInstance.Clusters(assignments: assignments)
    }

    /// Quote picks filtered to what the report may actually quote: logged,
    /// non-buttons reaches of THIS week, capped at the contract's sizes.
    private static func validated(quotes: StudyDeskAnswer.Quotes,
                                  week: WeekInstance) -> WeekInstance.Quotes? {
        let quotable = Set(week.loggedReaches
            .filter { $0.inputMethod != "buttons" }
            .map(\.id))
        let top = Array(quotes.top.filter(quotable.contains).prefix(3))
        var perCluster: [String: [UUID]] = [:]
        for (cluster, ids) in quotes.perCluster {
            let kept = Array(ids.filter(quotable.contains).prefix(2))
            if !kept.isEmpty { perCluster[cluster] = kept }
        }
        guard !top.isEmpty || !perCluster.isEmpty else { return nil }
        return WeekInstance.Quotes(top: top.isEmpty ? nil : top,
                                   perCluster: perCluster.isEmpty ? nil : perCluster)
    }

    // MARK: - Time plumbing

    /// "2026-08-17" for a date, in the study's own calendar.
    private static func dayString(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Local wall-clock components, re-encoded against the fixed UTC study
    /// calendar (`StudyFormat.calendar`) — the metrics layer's stated input
    /// convention for live callers.
    private static func wallClockUTC(_ date: Date, calendar: Calendar) -> Date {
        let c = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date)
        return StudyFormat.calendar.date(from: c) ?? date
    }
}

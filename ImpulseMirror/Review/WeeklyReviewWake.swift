import Foundation
import SwiftData

/// The one wake sequence, in one place, behind the Pro beta gate (0075).
///
/// Before this file the four-line ritual — renew the key, generate if a close
/// is owed, flush the receipt outbox, re-arm the background task — was
/// copy-pasted at three sites (two in the old multi-mirror home, one in
/// `BackgroundReviewTask.run`), which is exactly the shape that lets a gate
/// get added to two of them. Every wake source calls through here now, so
/// "locked devices do not run the pipeline" is one `guard`, not three.
///
/// A locked device neither calls the desk nor records a failed week: with no
/// gate, a non-subscriber's wake falls through to the pilot route, 404s
/// against a desk with `PILOT_MODE` off, resolves no writer, and settles the
/// week as `.failed` — a ledger entry and a network call for a feature the
/// user cannot see. The re-arm still happens (harmless: it only schedules),
/// so the background schedule is live the moment the gate opens.
enum WeeklyReviewWake {
    /// The gate and the pipeline's collaborators are injectable for the same
    /// reason `generateIfDue`'s are: so the locked and unlocked halves of the
    /// property above can each be asserted without a singleton in the way.
    /// The study collaborators (0083 WP5) follow suit: nil means the shipping
    /// singletons and the vaulted credit; tests hand in temp stores, a
    /// repo-rooted pack library, and a canned credit.
    @MainActor
    @discardableResult
    static func run(ctx: ModelContext,
                    now: Date = Date(),
                    source: ReviewRun.Source,
                    gate: ProBeta = .shared,
                    session: URLSession = .shared,
                    store: ReviewStore = .shared,
                    defaults: UserDefaults = .standard,
                    consent: TelemetryConsent = .shared,
                    outbox: ReviewOutbox? = nil,
                    runLog: ReviewRunLog? = nil,
                    announce: Bool = true,
                    studyReports: StudyReportStore? = nil,
                    studyProposals: StudyProposalsStore? = nil,
                    packs: StudyPackLibrary? = StudyPackLibrary.bundled,
                    studyCredit: ((Study) -> String?)? = nil) async -> StoredReview? {
        guard gate.isActive else {
            BackgroundReviewTask.arm(now: now)
            return nil
        }
        // 0053 — the resolver, not a default: the model writer when a usable
        // desk key is cached, and nothing otherwise. 0056 — renew first (a
        // no-op outside the window), and a week nobody can write is recorded
        // as failed rather than quietly written by something else.
        try? await ReviewWriterResolver.ensureProvisioned(session: session, now: now)
        let stored = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: now,
            writer: ReviewWriterResolver.current(now: now),
            store: store,
            defaults: defaults,
            consent: consent,
            outbox: outbox ?? .shared,
            runLog: runLog ?? .shared,
            source: source,
            announce: announce)
        // 0083 WP5, resequenced by Wave 3.5 — the study path, INSIDE the one
        // sequence (never a fourth wake copy): close the window if day 7
        // passed; at closingDue make the one desk call and persist the
        // proposals the closing UI sorts and picks from (phase A, idempotent);
        // and once the closing flow is complete, render from the week plus the
        // persisted proposals and archive the report (phase B, no desk call).
        // Behind the same gate as everything above, so a locked device's
        // study — there can be none, but the property holds anyway — costs no
        // desk call and no ledger row in either phase.
        await StudyReviewFlow.run(ctx: ctx, now: now, session: session,
                                  reports: studyReports ?? .shared,
                                  proposals: studyProposals ?? .shared,
                                  packs: packs,
                                  credit: studyCredit ?? { StudyCreditVault.credit(for: $0) },
                                  defaults: defaults)
        // 0063 — the finish ping, after the work rather than before it. If a
        // wake runs out of runtime the receipt stays owed and rides the next
        // one, which is the whole point of it being an outbox.
        await ReviewReceiptOutbox.flushOwed(defaults: defaults, session: session)
        BackgroundReviewTask.arm(now: now)
        return stored
    }
}

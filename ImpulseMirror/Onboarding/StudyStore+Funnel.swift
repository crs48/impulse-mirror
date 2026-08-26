import Foundation
import SwiftData

/// The funnel's store surface (0083 WP8) — in its own file, the
/// `StudyStore+Baseline` / `StudyStore+Closing` precedent, so WP8 never
/// amends `Core/StudyStore.swift` itself. Everything here goes through the
/// store's own lifecycle API (`start`, `markConfigured`, `begin`); the one
/// thing this file adds is the funnel's choreography around it.
extension StudyStore {

    // MARK: - Minting (step 4)

    /// Mint the funnel's study: `start` plus the baseline adoption (0082
    /// finding 3 — answers given before money are unattached `EntrySurvey`
    /// rows, and the study adopts the newest one the moment it exists).
    @discardableResult
    func startFunnelStudy(target: Target, packId: String,
                          purchaseTxnId: String?) throws -> Study {
        let study = try start(target: target, packId: packId,
                              purchaseTxnId: purchaseTxnId)
        adoptUnattachedBaseline(into: study)
        return study
    }

    /// Attach the newest unattached baseline survey to `study`. A no-op when
    /// the study already has one (adoption happens once, at minting) or when
    /// no unattached row exists ("Later" skipped every question — the
    /// report's `answers_echo` hides honestly).
    func adoptUnattachedBaseline(into study: Study) {
        guard study.entrySurvey == nil,
              let survey = baselineSurvey(for: nil) else { return }
        survey.study = study
        try? ctx.save()
    }

    /// Is there already a study minted from this purchase? The crash-window
    /// healer asks before redeeming a vaulted credit: the vault is written
    /// BEFORE the transaction finishes (`StudyPurchase.settle`), so a credit
    /// can outlive the minting it paid for — and must never mint twice.
    func containsStudy(purchaseTxnId: String) -> Bool {
        let d = FetchDescriptor<Study>(
            predicate: #Predicate { $0.purchaseTxnId == purchaseTxnId })
        return ((try? ctx.fetchCount(d)) ?? 0) > 0
    }

    // MARK: - Step 5's completion signal

    /// Is a study waiting on an automation fire for this target? True for
    /// `purchased` (walk not finished) and `configured` (killed between
    /// configure and begin — 0082's edge state, which must simply begin).
    func studyAwaitingAutomation(targetId: UUID) -> Bool {
        guard let study = activeStudy,
              study.target?.id == targetId,
              let state = study.stateKind else { return false }
        return state == .purchased || state == .configured
    }

    /// The verified fire, applied: `purchased → configured → active`, day 0
    /// beginning NOW (0082: the study begins at verification; no state may
    /// exist in which a paid week waits on a tap). Chained so the
    /// `configured`-but-killed edge resumes by simply beginning.
    ///
    /// Idempotent and deliberately quiet about state it does not own: a
    /// study that is already active, a study for another app, or no study at
    /// all are all no-ops — this is called from the intercept seam on every
    /// fire while a study awaits its automation, and from
    /// `OnboardingGate.completeIfSetupFinished` at launch.
    func beginStudyForVerifiedAutomation(targetId: UUID, now: Date = Date()) {
        // WP8 and WP9 built this same transition on parallel branches; the
        // store's `beginAtVerificationIfAwaited` is the one body (Wave 3
        // integration). This name survives for the funnel/gate callers.
        beginAtVerificationIfAwaited(targetId: targetId, now: now)
    }
}

import SwiftUI
import SwiftData

/// The closing flow's production host (0083 WP9, hosting WP6's flow
/// end-to-end): assemble the live week, build the `ClosingContext`, load any
/// draft, run `ClosingFlowView`, and land the outcome.
///
/// The division of labor is exactly what WP6's store-free design asks for:
/// - every draft change persists through `ClosingDraftStore` (force-quit
///   anywhere resumes at the same step),
/// - Pause just dismisses (the draft is already safe),
/// - Finish writes the `ClosingSurvey` whole via
///   `StudyStore.markClosingComplete`, clears the draft, and hands control
///   back to the home — which kicks the wake so the report builds without
///   waiting for the next foreground.
///
/// The desk's classify/piles/quotes answers arrive BEFORE the closing runs
/// (Wave 3.5's two-phase resequencing of WP9's flag 2): the wake's phase A
/// merges cluster ids into the `Reach` rows and persists the pile proposals
/// and quote picks in `StudyProposalsStore`, and this host reads both — the
/// rows through `StudyReviewFlow.assembleWeek`, the proposals through the
/// store it passes in — so the pile sort and the D3 quote pick appear
/// whenever proposals exist. A week the desk never answered (desk down, dead
/// credit, no credit) still degrades honestly: the empty stages self-skip
/// (`ClosingFlowModel` falls through them) and the closing is intro →
/// questions → intention.
struct ClosingHostView: View {
    let studyId: UUID
    /// Called after a successful finish, from the home: refresh + wake.
    var onFinished: () -> Void = {}

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    private let drafts = ClosingDraftStore()
    @State private var context: ClosingContext?
    @State private var draft: ClosingDraft?
    @State private var loaded = false

    var body: some View {
        Group {
            if let context {
                ClosingFlowView(
                    context: context,
                    draft: draft,
                    onDraftChanged: { drafts.save($0, studyID: studyId) },
                    onFinish: { outcome in finish(outcome) },
                    onPause: { dismiss() })
            } else if loaded {
                // The week could not be assembled (no such study — a stale
                // presentation). Never a dead end.
                ContentUnavailableView("Nothing to close",
                                       systemImage: "checkmark.circle")
                    .background(Tokens.surface.ignoresSafeArea())
                    .onTapGesture { dismiss() }
            } else {
                Tokens.surface.ignoresSafeArea()
            }
        }
        .task { build() }
    }

    private func build() {
        defer { loaded = true }
        draft = drafts.load(studyID: studyId)
        context = Self.assembleContext(studyId: studyId, ctx: ctx,
                                       packs: StudyPackLibrary.bundled,
                                       proposals: .shared)
    }

    /// The host's one assembly, factored static so it is unit-testable
    /// without a view tree: the live week (rows carry the phase-A cluster
    /// ids) PLUS the persisted proposals (piles for the sort, top quotes for
    /// D3), built into WP6's context. Nil only when the study does not exist
    /// (a stale presentation).
    @MainActor
    static func assembleContext(studyId: UUID,
                                ctx: ModelContext,
                                packs: StudyPackLibrary?,
                                proposals: StudyProposalsStore) -> ClosingContext? {
        let store = StudyStore(context: ctx)
        guard let study = store.study(id: studyId) else { return nil }
        let week = StudyReviewFlow.assembleWeek(for: study, ctx: ctx,
                                                packs: packs,
                                                proposals: proposals)

        // Door-seeded intention chips are WP5/WP8 data; until they are
        // plumbed, the one honest standing option is the no-change door
        // (0081's Week-2 chip vocabulary). Free text always stands beside it.
        let options = [IntentionOption(doorID: .noChangeKeepWatching,
                                       label: "Change nothing, keep watching")]
        if let templates = try? packs?.templates() {
            return ClosingContext.build(week: week, templates: templates,
                                        intentionOptions: options)
        }
        // No templates is a build problem, not a user state (the
        // StudyReviewFlow posture): the flow still completes, just with
        // no detector questions.
        FailureLog.shared.record(.reviewFetchThrew, detail: "closing templates missing")
        return ClosingContext(appName: week.study.appName,
                              weekIndex: week.study.weekIndex,
                              reasonsCount: week.loggedReaches.count,
                              units: SortEngine.units(from: week),
                              questions: [],
                              quoteOptions: [],
                              intentionOptions: options)
    }

    private func finish(_ outcome: ClosingOutcome) {
        let store = StudyStore(context: ctx)
        do {
            try store.markClosingComplete(studyId: studyId, outcome: outcome)
            drafts.clear(studyID: studyId)
        } catch {
            // The draft still holds everything; the next entry resumes at
            // the intention step rather than losing a word.
            FailureLog.shared.record(.dataSaveThrew, detail: "closing complete")
        }
        dismiss()
        onFinished()
    }
}

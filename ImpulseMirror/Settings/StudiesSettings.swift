import SwiftUI
import SwiftData

/// The Studies section of Settings (0083 WP9) — standing where the
/// Subscription section stood (0069's `SubscriptionSettingsSection`, now
/// unlinked; WP10 deletes the file). One-off week studies have no plan, no
/// renewal date, and no switch/cancel verbs, so this section is small on
/// purpose: what is running, what has finished, and browse mode's delete
/// door for funnel data (0082 risk item).
struct StudiesSettingsSection: View {
    @Environment(\.modelContext) private var ctx

    @State private var statusLine = ""
    @State private var archivedCount = 0
    @State private var orphanAnswers = 0
    @State private var confirmingDelete = false

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text("Week studies")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                Text(statusLine)
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
            .task { refresh() }

            // The funnel-data delete door (0082): baseline answers typed by
            // someone who never started a study sit on-device indefinitely —
            // local, private, and resumable — so browse mode owes them a
            // way out (0076's removal discipline extends to funnel data).
            // Only shown when there is something to delete; answers attached
            // to a study are that study's record and are not touched here.
            if orphanAnswers > 0 {
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Label("Delete saved answers", systemImage: "trash")
                }
                .confirmationDialog(
                    "Delete the answers you typed before deciding not to start a study?",
                    isPresented: $confirmingDelete, titleVisibility: .visible
                ) {
                    Button("Delete answers", role: .destructive) { deleteOrphans() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This removes baseline answers not attached to any study. "
                         + "Answers that belong to a study stay with it.")
                }
            }

            // Gate D4 (0083): the App Review path. The disclosed access code
            // unlocks this row in a shipping build (2.3.1: disclosed, not
            // dormant), and a reviewer taps it to receive a completed demo
            // study — closing flow and report walkable without a 7-day wait.
            // `seedDemoStudy` is idempotent and refuses over a live study.
            // Keyed on `isUnlocked`, not entitlement: this is a developer
            // door, not a product feature (0075's separation).
            if ProBeta.shared.isUnlocked {
                Button {
                    DemoSeed.seedDemoStudy(ctx)
                } label: {
                    Label("Open the demo study", systemImage: "sparkles")
                }
            }
        } header: {
            Text("Studies")
        } footer: {
            Text("A study is one app, one week, one report. Nothing renews "
                 + "and nothing is recorded outside a study.")
        }
    }

    private func refresh() {
        let store = StudyStore(context: ctx)
        archivedCount = store.archivedStudies.count
        orphanAnswers = store.unattachedBaselineCount
        if let live = store.activeStudy {
            let app = live.target?.displayName ?? "your app"
            switch live.stateKind {
            case .purchased, .configured:
                statusLine = "\(app): paid, waiting on setup."
            case .active:
                if let startsAt = live.startsAt {
                    statusLine = "\(app): \(HomePhrase.dayLabel(HomeMode.dayNumber(startsAt: startsAt, now: Date())).lowercased())."
                } else {
                    statusLine = "\(app): waiting on day 1."
                }
            case .closingDue:
                statusLine = live.closingSurvey == nil
                    ? "\(app): week complete, closing questions waiting."
                    : "\(app): building your report."
            default:
                statusLine = "No study running."
            }
        } else if archivedCount > 0 {
            statusLine = archivedCount == 1
                ? "No study running. 1 finished report in your archive."
                : "No study running. \(archivedCount) finished reports in your archive."
        } else {
            statusLine = "No study running."
        }
    }

    private func deleteOrphans() {
        let store = StudyStore(context: ctx)
        try? store.deleteUnattachedFunnelData()
        refresh()
    }
}

/// The funnel-data cleanup (0082 risk item), on the store so the rule is
/// testable without the Settings screen: unattached `EntrySurvey` rows are
/// the baseline answers of someone who answered and never bought; deleting
/// them is theirs to ask for. Rows attached to a study are that study's
/// record and are never touched here.
extension StudyStore {
    var unattachedBaselineCount: Int {
        (try? ctx.fetchCount(FetchDescriptor<EntrySurvey>(
            predicate: #Predicate { $0.study == nil }))) ?? 0
    }

    /// Deletes every unattached baseline row. Returns how many went.
    @discardableResult
    func deleteUnattachedFunnelData() throws -> Int {
        let orphans = try ctx.fetch(FetchDescriptor<EntrySurvey>(
            predicate: #Predicate { $0.study == nil }))
        for row in orphans { ctx.delete(row) }
        try ctx.save()
        return orphans.count
    }
}

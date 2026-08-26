import SwiftUI

/// The study report behind the 0054 flat `AppLock` gate — the same one
/// switch that locks the journal and locked the wrapped review cover before
/// the swap retired it (WP7-swap flag 5: the new report surfaces owed the
/// gate the old cover carried). Wraps `StudyReportView` wherever a REAL
/// report opens — the home's archive/report destinations and the announce
/// router's cover. The sample report and the DEBUG Report Lab render
/// fixture data and stay ungated on purpose.
///
/// Same rules as `JournalsListView`'s gate: no auto-auth on appear, and
/// backgrounding re-locks.
struct LockedReportView: View {
    let document: StudyReport

    @Environment(\.scenePhase) private var scenePhase
    @State private var unlocked = false

    var body: some View {
        Group {
            if AppLock.shared.isActive && !unlocked {
                lockScreen
            } else {
                StudyReportView(document: document)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if AppLock.shouldRelock(on: phase) { unlocked = false }
        }
    }

    private var lockScreen: some View {
        ContentUnavailableView {
            Label("Private", systemImage: "lock.fill")
        } description: {
            Text("Your report is locked. Unlock with \(BiometricLock.uiName) to view it.")
        } actions: {
            Button("Unlock") {
                Task { unlocked = await BiometricLock.authenticate(reason: "View your report") }
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

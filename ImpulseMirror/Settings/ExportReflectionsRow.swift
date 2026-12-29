import SwiftData
import SwiftUI

/// The export row — a user feature since 0086, promoted out of the Developer
/// section for the free launch: your data is yours, so the door out is always
/// visible, not a developer tool. It lives in Settings' Privacy section
/// because that section is about who can see your words, and this row is the
/// one that lets them leave the device — which is also why the flat app lock
/// still covers it (0054): the JSON holds every reflection in full, so the
/// button authenticates before it writes a byte.
///
/// "your data", not "your reflections", since 0093: the file is the whole
/// reach log now, wordless rows included, and the label should not promise
/// less than it hands over.
///
/// The share file is cleaned up when the sheet closes (0054 review): the
/// full-text JSON should not outlive its Face ID gated moment in tmp.
///
/// **The row latches while it works** (0093). Measured on the simulator, the
/// write costs 1.1s at a year of heavy use (36.5k reaches, 6.3MB; 0094), about
/// five times that on iOS 17, and it grows with the history. Two things follow,
/// and only one of them is fixed here: a second tap can no longer queue a
/// second write or a second Face ID prompt, which is what `isWriting` is for.
/// The frozen UI is NOT fixed, because `ReflectionsExport.write` is
/// `@MainActor` and synchronous — see its note on writing off the main thread,
/// the change that would actually free it. So the spinner marks that the work
/// was started, not progress through it; there is nothing to report progress
/// against.
struct ExportReflectionsRow: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase

    @State private var exportItem: ExportItem?
    @State private var isWriting = false

    var body: some View {
        Button {
            Task {
                isWriting = true
                defer { isWriting = false }
                // Two frames, not a `Task.yield()` (0093 review). A yield only
                // reschedules on the main actor, which does not guarantee the
                // CoreAnimation commit for the latch has happened — so the
                // spinner could lose the race with a write that then holds the
                // main thread for seconds. Sleeping outlasts the commit. The
                // latch itself does not depend on this: `.disabled` is applied
                // the moment the state is set, so the second tap is refused
                // either way. This is only about the spinner being seen.
                try? await Task.sleep(nanoseconds: 32_000_000)
                if AppLock.shared.isActive,
                   !(await BiometricLock.authenticate(reason: "Export your data")) {
                    return
                }
                if let written = ReflectionsExport.write(ctx: ctx) {
                    exportItem = ExportItem(written: written)
                }
            }
        } label: {
            HStack {
                Label("Export your data", systemImage: "square.and.arrow.up")
                if isWriting {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isWriting)
        // On the row, not a Section: modifiers directly on a `Section` can
        // fall outside what a `Form` recognises as its rows.
        .sheet(item: $exportItem, onDismiss: { ReflectionsExport.cleanup() }) { item in
            ExportDataSheet(written: item.written)
        }
        // Leaving for the AI app is the usual next step here (0094), so the
        // drawer must not wait open behind the lock: whoever picks the phone up
        // next would find the whole log one tap from being sent. `.background`,
        // so the share sheet and Control Center do not close it.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, AppLock.shared.isActive { exportItem = nil }
        }
    }

    private struct ExportItem: Identifiable {
        let id = UUID()
        let written: ReflectionsExport.Written
    }
}

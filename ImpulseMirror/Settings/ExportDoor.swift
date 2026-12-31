import SwiftData
import SwiftUI

/// The way to the export drawer (0094), from Settings and from the end of the
/// Overview. One object, so that both take the same steps in the same order:
/// latch, app lock, write, drawer.
///
/// The file holds every reflection in full, so the flat app lock covers this
/// door wherever it stands (0054), and it is asked for before a byte is written.
///
/// **It latches while it works** (0093). Measured on the simulator, the write
/// costs 1.1s at a year of heavy use (36.5k reaches, 6.3MB; 0094), about five
/// times that on iOS 17, and it grows with the history. Two things follow, and
/// only one of them is fixed here: a second tap can no longer queue a second
/// write or a second Face ID prompt, which is what `isWriting` is for. The
/// frozen UI is NOT fixed, because `ReflectionsExport.write` is `@MainActor` and
/// synchronous; see its note on writing off the main thread, the change that
/// would actually free it. So a spinner marks that the work was started, not
/// progress through it; there is nothing to report progress against.
@MainActor
@Observable
final class ExportDoor {
    struct Drawer: Identifiable {
        let id = UUID()
        let written: ReflectionsExport.Written
    }

    private(set) var isWriting = false
    /// What the drawer is showing. Nil while it is closed.
    var drawer: Drawer?

    private let unlock: @MainActor () async -> Bool
    private var work: Task<Void, Never>?

    /// - Parameter unlock: the app lock, injectable because a simulator without a
    ///   passcode never asks.
    init(unlock: @escaping @MainActor () async -> Bool = ExportDoor.askTheAppLock) {
        self.unlock = unlock
    }

    static func askTheAppLock() async -> Bool {
        guard AppLock.shared.isActive else { return true }
        return await BiometricLock.authenticate(reason: "Export your data")
    }

    func open(_ ctx: ModelContext) {
        // Here rather than in the task, which starts a turn later: two taps in
        // one turn would both have found it open.
        guard !isWriting else { return }
        isWriting = true
        work = Task {
            defer { isWriting = false }
            // Two frames, not a `Task.yield()` (0093 review). A yield only
            // reschedules on the main actor, which does not guarantee the
            // CoreAnimation commit for the latch has happened, so the spinner
            // could lose the race with a write that then holds the main thread
            // for seconds. Sleeping outlasts the commit.
            try? await Task.sleep(nanoseconds: 32_000_000)
            // Asked again after the lock: it waits for as long as they take.
            guard !Task.isCancelled, await unlock(), !Task.isCancelled,
                  let written = ReflectionsExport.write(ctx: ctx) else { return }
            drawer = Drawer(written: written)
        }
    }

    /// Closed by the app rather than by a swipe. The file is deleted here as
    /// well, because a drawer that is already gone has no `onDismiss` to call.
    /// Without a drawer there is none of ours: a Mac can have a second window,
    /// and what lies there then is what that one is offering.
    func close() {
        guard drawer != nil else { return }
        drawer = nil
        ReflectionsExport.cleanup()
    }

    /// Not wanted any more, open or still on its way: the page has gone, or a
    /// question from outside has come. Only closing it was not enough. The lock
    /// was still asking then, and the right face opened the drawer over the
    /// question.
    func callOff() {
        work?.cancel()
        close()
    }
}

extension View {
    /// Where the drawer hangs. On something that stays: a page that re-locks
    /// takes its contents away, and a drawer hanging on those would leave the
    /// file behind.
    func exportDrawer(_ door: ExportDoor) -> some View {
        modifier(ExportDrawer(door: door))
    }
}

private struct ExportDrawer: ViewModifier {
    @Bindable var door: ExportDoor
    @Environment(\.scenePhase) private var scenePhase
    @State private var reflectionRouter = ReflectionRouter.shared

    func body(content: Content) -> some View {
        content
            // The file is cleaned up when the drawer closes (0054 review): the
            // full-text JSON should not outlive its Face ID gated moment in tmp.
            .sheet(item: $door.drawer, onDismiss: { ReflectionsExport.cleanup() }) {
                ExportDataSheet(written: $0.written)
            }
            // Leaving for the AI app is the usual next step here (0094), so the
            // drawer must not wait open behind the lock: whoever picks the phone
            // up next would find the whole log one tap from being sent.
            // `.background`, so the share sheet and Control Center do not close it.
            // A Mac may never get there while a window is open, so there the
            // drawer stays: it says `.inactive` also when the app they share to
            // comes forward, and closing takes away the file it is reading.
            // Closed, not called off: a passcode screen may count as leaving too.
            .onChange(of: scenePhase) { _, phase in
                if phase == .background, AppLock.shared.isActive { door.close() }
            }
            // The stand-down (0087 review pass 4, `TargetsListView`'s pattern): a
            // reflection from outside sweeps the drawer away through UIKit, which
            // never tells this binding, and SwiftUI would put it back afterwards.
            .onChange(of: reflectionRouter.pending) { _, pending in
                guard let pending, !pending.startsInApp else { return }
                door.callOff()
            }
            .onDisappear { door.callOff() }
    }
}

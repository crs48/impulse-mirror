#if os(iOS)
import UIKit
#endif

/// Time to finish something once the app has left the screen (0094).
///
/// iOS puts an app to sleep moments after that, in the middle of whatever it was
/// doing, and may end it without ever waking it again. Asked beforehand, it lets
/// the work go on for about half a minute.
@MainActor
enum ExtraTime {
    /// Asks for it. What comes back gives it back, and has to be called once the
    /// work is done.
    static func ask(for work: String) -> @MainActor () -> Void {
        #if os(iOS)
        let grant = Grant()
        // The end is ours to make even when it is not done: iOS ends an app that
        // holds on to its time.
        grant.id = UIApplication.shared.beginBackgroundTask(withName: work) { grant.giveBack() }
        return grant.giveBack
        #else
        return {}   // a Mac lets an app go on
        #endif
    }

    #if os(iOS)
    @MainActor
    private final class Grant {
        var id = UIBackgroundTaskIdentifier.invalid

        func giveBack() {
            guard id != .invalid else { return }
            let mine = id
            id = .invalid
            UIApplication.shared.endBackgroundTask(mine)
        }
    }
    #endif
}

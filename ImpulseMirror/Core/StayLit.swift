#if os(iOS)
import UIKit

/// Keeps the phone from locking itself while a question is new (0094).
///
/// Thinking is not leaving. An iPhone nobody touches goes dark after as little
/// as thirty seconds, that sends the app to the background, and there an
/// untouched question closes. So for its first two minutes it stays lit, and
/// what closes it is something they did: swiping up, or the side button.
@MainActor
enum StayLit {
    nonisolated static let time: Duration = .seconds(120)

    /// Whether a question is new right now. A recording that ends asks, because
    /// it switches off its own light and not this one.
    private(set) static var isOn = false

    /// For as long as the question `isUp`, and no longer than `time`. Runs in a
    /// task that ends with the question.
    static func whileNew(for time: Duration = time, isUp: () -> Bool) async {
        guard isUp() else { return }
        isOn = true
        UIApplication.shared.isIdleTimerDisabled = true
        try? await Task.sleep(for: time)
        // Another question took the place of this one and is new itself.
        if Task.isCancelled, isUp() { return }
        isOn = false
        // A recording asks for the same thing, and hands it back when it ends.
        guard !JournalRecorder.shared.isRecording else { return }
        UIApplication.shared.isIdleTimerDisabled = false
    }
}
#endif

import SwiftUI

/// The one per-app setup surface (0031), reused by onboarding **and** the
/// add-a-mirror flow so they can't drift.
///
/// 0072 moved the teaching itself into `ShortcutSetupGuide` and left this as
/// the add-a-mirror flow's chrome around it. Before that, this screen was a
/// single sentence and an "Open Shortcuts" button while onboarding was about
/// to grow a properly guided version — which is exactly the drift the doc
/// comment above has always warned about. Now there is one walk, and this
/// sheet inherits every improvement to it.
///
/// `onDone` is the host's continue/dismiss — advance onboarding, or dismiss the sheet.
/// `onUntrack` (optional) renders a visible untrack row — the discoverable counterpart
/// to the row swipe in `TrackedAppsView`; hosts that can't untrack (onboarding) omit it.
struct AppSetupView: View {
    let target: Target
    var onDone: () -> Void
    var onUntrack: (() -> Void)? = nil

    var body: some View {
        ShortcutSetupGuide(target: target, onDone: onDone, onUntrack: onUntrack)
    }
}

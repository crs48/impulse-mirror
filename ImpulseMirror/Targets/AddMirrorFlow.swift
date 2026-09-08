import SwiftUI
import SwiftData

/// Adding a mirror, as two steps: choose how it asks, then connect it
/// (Ananta, 2026-09-08).
///
/// 0090 put the style on the setup guide as a row, on the reasoning that
/// someone adding their eighth mirror already has an opinion and should not be
/// walked through a screen for it. On device that row read as a stray control
/// inside a six-step instruction card — a setting sitting in the middle of a
/// walkthrough, with no relationship to the steps above or below it. The
/// opinion is real; the place was wrong. Asked first, on its own screen, it is
/// one decision made and closed before the connecting starts, and someone who
/// knows what they want answers it in a tap.
///
/// So the add flow now walks the same two steps onboarding does
/// (`OnboardingHost`): style, then `ShortcutSetupGuide`. One walk, in the same
/// order, wherever a mirror is made.
///
/// Forward-only, and it moves the way onboarding moves — in from the trailing
/// edge, out by the leading one. The style is not lost by going forward: every
/// mirror's own screen carries `MirrorStyleRow`, and Settings → Mirror styles
/// lists all of them.
struct AddMirrorFlow: View {
    let target: Target
    /// Whether to open on the style step. False when the tap only *resumed*
    /// setup on a mirror that was already tracked: that user is coming back to
    /// finish an automation, and asking the style question again would be the
    /// screen forgetting they had answered it.
    var asksStyle: Bool
    /// Whether the guide offers the remove row — `TrackedAppsView`'s rule,
    /// passed through: only a mirror that existed before the tap.
    var onUntrack: (() -> Void)?
    /// Close the whole cover.
    var onClose: () -> Void

    @Environment(\.modelContext) private var ctx

    private enum Step { case style, setup }
    @State private var step: Step

    init(target: Target, asksStyle: Bool,
         onUntrack: (() -> Void)? = nil, onClose: @escaping () -> Void) {
        self.target = target
        self.asksStyle = asksStyle
        self.onUntrack = onUntrack
        self.onClose = onClose
        _step = State(initialValue: asksStyle ? .style : .setup)
    }

    /// Onboarding's own step transition, for the same reason it has one: the
    /// two screens are a sequence, and a cut between them reads as a second
    /// screen thrown at you rather than as the next thing.
    private static let move = AnyTransition.asymmetric(
        insertion: .move(edge: .trailing),
        removal: .move(edge: .leading))

    var body: some View {
        // A ZStack so the outgoing step is still in the tree while it leaves.
        ZStack {
            content
        }
        // Set here rather than on each branch: mid-transition both branches
        // are mounted, and two navigation titles racing gives a bar that
        // flickers between them.
        .navigationTitle(step == .style ? "Mirror Style" : "Set Up \(target.displayName)")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", action: onClose)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .style:
            // A step, not a presentation: `advance` moves the user on, so the
            // picker must not dismiss anything of its own (doing so would ask
            // the cover to close on the tap that means "continue").
            StylePickerView(app: target.displayName,
                            current: target.mirrorStyle,
                            commitTitle: "Continue",
                            dismissesOnCommit: false) { style in
                MirrorStyleWriter.apply(style, to: target, in: ctx)
                withAnimation(Motion.transition) { step = .setup }
            }
            .transition(Self.move)
        case .setup:
            // `onDone` cannot fire from here: under a navigation bar the
            // guide drops its own "Set up later" row, because the Close in
            // the bar is that same exit. Wired to it anyway so the two agree
            // if the guide ever grows a finish action for this host.
            AppSetupView(target: target, onDone: onClose, onUntrack: onUntrack)
                .transition(Self.move)
        }
    }
}

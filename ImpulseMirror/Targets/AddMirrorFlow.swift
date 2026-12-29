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
///
/// A mirror the person named themself (0094) takes this walk only if they ask to
/// connect it to an app. As it is, it is finished.
///
/// Where a tap in the catalog lands, as a value rather than as three branches
/// inside a view (2026-09-08).
///
/// It is extracted for the same reason `MirrorCreation` was: the rule has
/// three inputs and two flags that must move together, and the flags were set
/// from two places in `TrackedAppsView.open` with nothing checking they
/// agreed. `asksStyle` and `showsUntrack` are opposites by construction here —
/// a mirror you are making has no history to remove, and one you are coming
/// back to has already answered the style question — which is exactly the pair
/// that would have drifted apart the first time a fourth case appeared.
enum AddMirrorRoute: Equatable {
    /// The short manage sheet: a mirror whose automation has fired needs no
    /// instructions, only the one fact and the one act (0078).
    case manage
    /// The two-step cover. `asksStyle` opens it on the style step rather than
    /// the guide; `showsUntrack` renders the guide's remove row.
    case setup(asksStyle: Bool, showsUntrack: Bool)
    /// A mirror that only ever asks when it is tapped (0094). There is no
    /// automation to finish or to vouch for, so it gets the short page about
    /// using it rather than the guide or the manage sheet.
    case named(showsUntrack: Bool)

    /// A tap that MAKES a mirror: a new row, or an untracked one revived.
    /// It asks the style, and offers no removal — the row read as an exit
    /// from a task barely started (Ananta, 2026-08-24).
    static let creating = AddMirrorRoute.setup(asksStyle: true, showsUntrack: false)

    /// A tap on a row that already has a `Target`.
    ///
    /// `wasTracked` is read BEFORE `MirrorCreation.retrack` flips it, because
    /// that is the whole question: an untracked row being revived is a mirror
    /// being made, and a tracked one is a mirror being returned to.
    ///
    /// Note what is NOT routed through here: a row with no `Target` at all.
    /// `setupPending` is `false` on macOS unconditionally
    /// (`AutomationVerification`), so a brand-new mirror asked this way would
    /// land on a sheet telling a Mac user it is already connected. The
    /// creating case is a constant for that reason, not a derivation.
    static func existing(wasTracked: Bool, setupPending: Bool,
                         byHandOnly: Bool = false) -> AddMirrorRoute {
        if byHandOnly { return .named(showsUntrack: wasTracked) }
        guard setupPending else { return .manage }
        return wasTracked ? .setup(asksStyle: false, showsUntrack: true) : .creating
    }

    /// The same for a row in hand, so no caller has to pair the questions up.
    static func existing(_ target: Target, wasTracked: Bool) -> AddMirrorRoute {
        existing(wasTracked: wasTracked,
                 setupPending: AutomationVerification.setupPending(for: target),
                 byHandOnly: AutomationVerification.isByHandOnly(target))
    }
}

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
                            opensApp: !target.isCustom,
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

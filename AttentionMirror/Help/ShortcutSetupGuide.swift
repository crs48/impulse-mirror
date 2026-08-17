import SwiftUI

/// "Connect it with Apple Shortcuts" (0072) — the guided walk, and the one
/// place it is written.
///
/// This is the step every app in this category hits and most users fail at:
/// iOS offers no API to create a personal automation and no deep link to the
/// new-automation screen, so the automation has to be built by hand and all we
/// can do is name its ingredients exactly and open the right tab. The three
/// steps below name them: the trigger, the action, and what it looks like when
/// it worked.
///
/// Shared by onboarding and by `AppSetupView`'s add-a-mirror sheet, per 0031's
/// rule that there is exactly one per-app setup surface "so they can't drift".
/// The guide owns the teaching; each host supplies its own chrome — onboarding
/// its flow, `AppSetupView` its Close and its untrack row.
struct ShortcutSetupGuide: View {
    /// What the host already provides above this view.
    ///
    /// The two hosts differ in a way the guide cannot guess at: onboarding is
    /// a bare full-screen step, while the add-a-mirror sheet arrives inside a
    /// `NavigationStack` that already carries a title and a Close button.
    /// Drawn the same in both, the sheet got two titles stacked and twice the
    /// top spacing.
    enum Chrome {
        /// No navigation bar: the guide draws its own title and the standard
        /// top inset for a bar-less screen.
        case standalone
        /// A navigation bar above, carrying the title. The guide starts at the
        /// subtitle, on the ordinary under-bar spacing the home screen uses.
        case underNavigationBar
    }

    let target: Target
    /// Called after Shortcuts is opened, and by "Set up later".
    var onDone: () -> Void
    /// Hosts that can untrack render a row for it; onboarding passes nil.
    var onUntrack: (() -> Void)?
    var chrome: Chrome = .standalone

    @Environment(\.openURL) private var openURL

    private var app: String { target.displayName }

    /// The action's name as it appears in Shortcuts. Quoted in step 2 because
    /// the user has to find this exact string in a long list.
    private static let actionName = "Reflect Before Opening"

    /// Title Case, per the app's rule on `PrimaryAction`: short prepositions
    /// stay lowercase, so "with" does and "It" does not. This read "Connect it
    /// with Apple Shortcuts" until 2026-08-16 — sentence case, on a screen
    /// whose title is a navigation title in everything but implementation, and
    /// sitting one swipe after "Create Your First Mirror".
    private static let title = "Connect It with Apple Shortcuts"
    private static let subtitle =
        "A minute in Apple\u{2019}s Shortcuts app, once, and you\u{2019}re set."

    private var steps: [(title: String, detail: String)] {
        [
            ("Create an automation",
             "In Shortcuts: Automation, then New. When \(app) opens, run immediately."),
            ("Add the action",
             "Choose \u{201C}\(Self.actionName)\u{201D} and set it to \(app). Same app, both places."),
            ("Done",
             "\(app) now opens with your pause in front of it."),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Standalone draws its own header, in the shared component the
                // picker uses, so the two steps of the flow keep one rhythm.
                // Under a bar the title is the bar's, so only the line is
                // drawn — the sheet got two stacked titles when it was not.
                if chrome == .standalone {
                    OnboardingScreenHeader(title: Self.title, subtitle: Self.subtitle)
                } else {
                    Text(Self.subtitle)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: Tokens.Space.l) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        stepRow(number: index + 1, title: step.title, detail: step.detail)
                    }
                }
                .padding(.top, OnboardingScreenHeader.toContent)

                if let onUntrack {
                    Button(role: .destructive) { onUntrack() } label: {
                        Label("Remove \(app) Mirror", systemImage: "minus.circle")
                            .font(.amBody)
                    }
                    .padding(.top, Tokens.Space.xl)
                    // 0074 — kept in step with the mirror's own removal confirm,
                    // which is the other door to this act. Two surfaces for one
                    // act is fine; two accounts of what it does is not. "Stops
                    // asking" is now literally true on every seam, where before
                    // this it only meant the app left the Shortcuts App-field
                    // picker.
                    Text("\(app) stops asking before it opens, and it leaves your home screen. "
                         + "Your history is kept. Add the mirror back anytime to see it.")
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Tokens.Space.xs)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            // Bar-less screens open on the standard inset; under a bar, the
            // ordinary under-bar step the home screen uses.
            .padding(.top, chrome == .standalone ? OnboardingLayout.topInset : Tokens.Space.m)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                // The escape hatch, and the only one in the flow (0072): this
                // is the step a person may genuinely be unable to finish right
                // now, and stranding them here is worse than letting them out
                // with the Mirror created and the automation pending.
                SecondaryAction("Set up later", action: onDone)
                PrimaryAction("Open Shortcuts") {
                    // The Automations tab: the safe, stable path. A
                    // create-automation deep link exists but is undocumented.
                    if let url = ShortcutsApp.automationsTab { openURL(url) }
                    onDone()
                }
            }
        }
    }

    private func stepRow(number: Int, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: Tokens.Space.m) {
            Text("\(number)")
                .font(.amLabel)
                .foregroundStyle(Tokens.onChip)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Tokens.chip))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
                Text(detail)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        // One utterance per step: VoiceOver reading "1" as its own element,
        // then a title, then a detail, turns three steps into nine stops.
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number). \(title). \(detail)")
    }
}

import SwiftUI

/// A canvas-screen empty (or locked) state (0068).
///
/// `ContentUnavailableView` stays the right call on a utility `List` — 0060
/// phase 4 decided those screens SHOULD look like system screens and inherit
/// only the ground. On a canvas screen it lands as a grey system illustration
/// in SF Pro with a system-blue button underneath, on paper chosen and defended
/// three paragraphs deep. The first thing a new user ever saw was that frame.
///
/// **The boundary, so this does not spread:** inside a `List`/`Form`, keep
/// `ContentUnavailableView`. On a screen that is otherwise ours — the home, the
/// three lock screens — use this. Getting it wrong in either direction is a
/// regression.
///
/// The action goes in an `ActionStack`, so the capsule lands on the same pixels
/// here as on every other screen in the app.
struct EmptyState<Actions: View>: View {
    let title: String
    let message: String
    var systemImage: String?
    @ViewBuilder var actions: () -> Actions

    init(title: String, message: String, systemImage: String? = nil,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: Tokens.Space.m) {
                if let systemImage {
                    Image(systemName: systemImage)
                        // Pinned: a hero glyph, sized as art rather than text.
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(Tokens.textTertiary)
                }
                Text(title)
                    .font(.amHeadline)
                    .foregroundStyle(Tokens.textPrimary)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // The gutter lives here, not on the outer stack: ActionStack
            // supplies its own, and doubling it would inset the capsule.
            .padding(.horizontal, Tokens.gutter)
            Spacer(minLength: 0)
            ActionStack { actions() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

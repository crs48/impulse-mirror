import SwiftUI

/// "Request an app" (0065): one field, one button, three possible answers.
///
/// The copy is signed off and deliberately spare. It does **not** promise we
/// will add the app, does not caveat that some apps register no URL scheme we
/// can use (true of a minority, and a caveat aimed at them would cost a third
/// of a three-sentence sheet read by everyone), and does not mention tracked
/// sites as a workaround. One subject.
struct AppRequestSheet: View {
    /// Pre-filled from the catalog search that failed, so the common case is a
    /// confirmation rather than a second round of typing.
    let initialName: String
    var onDismiss: () -> Void

    @State private var name: String
    @State private var phase: Phase = .composing
    @FocusState private var focused: Bool

    init(initialName: String = "", onDismiss: @escaping () -> Void) {
        self.initialName = initialName
        self.onDismiss = onDismiss
        _name = State(initialValue: initialName)
    }

    private enum Phase: Equatable {
        case composing
        case sending
        case answered(AppRequest.Outcome)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            switch phase {
            case .composing, .sending: composer
            case .answered(let outcome): answer(outcome)
            }
        }
        .padding(.top, Tokens.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Tokens.surface.ignoresSafeArea())
        .onAppear { focused = true }
    }

    // MARK: Composing

    private var composer: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            Text("Tell us which app you'd like Attention Mirror to support.")
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
                .padding(.horizontal, Tokens.gutter)

            TextField("App name", text: $name)
                .font(.amBody)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { if isValid { submit() } }
                .padding(Tokens.Space.m)
                .background(Tokens.surfaceRaised, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, Tokens.gutter)

            // Only once they are near it. A counter from the first keystroke
            // reads as a warning about a limit nobody was going to hit.
            if name.count > AppRequest.maxLength - 16 {
                Text("\(name.count) / \(AppRequest.maxLength)")
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
                    .padding(.horizontal, Tokens.gutter)
            }

            Spacer()

            ActionStack {
                SecondaryAction("Cancel") { onDismiss() }
                PrimaryAction(phase == .sending ? "Sending" : "Send") { submit() }
                    .disabled(!isValid || phase == .sending)
            }
        }
    }

    private var isValid: Bool { AppRequest.normalize(name) != nil }

    private func submit() {
        guard isValid else { return }
        phase = .sending
        Task {
            guard let outcome = await AppRequest.submit(name) else {
                phase = .composing
                return
            }
            phase = .answered(outcome)
        }
    }

    // MARK: Answered

    @ViewBuilder
    private func answer(_ outcome: AppRequest.Outcome) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            Text(message(for: outcome))
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
                .padding(.horizontal, Tokens.gutter)

            Spacer()

            ActionStack {
                if outcome == .failed {
                    SecondaryAction("Cancel") { onDismiss() }
                    PrimaryAction("Try again") { phase = .composing }
                } else {
                    PrimaryAction("Done") { onDismiss() }
                }
            }
        }
    }

    private func message(for outcome: AppRequest.Outcome) -> String {
        switch outcome {
        case .inCatalog(let name):
            return "Good news. That one's already in the app as \(name)."
        case .onWishlist(let name):
            return "\(name) is on our wishlist too. We haven't found a working link for it yet. We'll let you know on the home screen if that changes."
        case .received:
            return "Thank you for your request. We will let you know on the home screen when this app is available."
        case .failed:
            return "Couldn't send that. Try again."
        }
    }
}

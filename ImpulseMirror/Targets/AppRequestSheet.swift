import SwiftUI

/// "Request an app" (0065): one field, and a prefilled email.
///
/// The app sends nothing. Tapping Send hands a draft to the user's own mail
/// client, exactly as **Report a problem** does — which is what keeps this
/// feature free of any App Store disclosure and leaves `privacy.md` at two
/// things the app can send. See `AppRequest`.
///
/// Two mechanisms, three answers. An app already in the catalog is answered
/// here and never becomes an email; a wishlist app says so and offers to send
/// anyway, because a request for something already queued is the most useful
/// vote we get; anything else goes straight to the composer.
///
/// The copy is signed off and deliberately spare. It does **not** promise we
/// will add the app, does not caveat that some apps register no URL scheme we
/// can use, and does not mention tracked sites as a workaround. One subject.
struct AppRequestSheet: View {
    /// Pre-filled from the catalog search that failed, so the common case is a
    /// confirmation rather than a second round of typing.
    let initialName: String
    var onDismiss: () -> Void

    @State private var name: String
    @State private var phase: Phase = .composing
    @FocusState private var focused: Bool
    @Environment(\.openURL) private var openURL

    init(initialName: String = "", onDismiss: @escaping () -> Void) {
        self.initialName = initialName
        self.onDismiss = onDismiss
        _name = State(initialValue: initialName)
    }

    private enum Phase: Equatable {
        case composing
        /// An answer we could give without sending anything.
        case answered(AppRequest.Outcome)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            switch phase {
            case .composing: composer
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
            // The home-screen promise lives HERE rather than in a confirmation
            // screen: with a mail hand-off we know the draft opened, never that
            // it was sent, so this reads as what happens *if* you send. There
            // is also no screen to return to — Mail takes over.
            Text("Tell us which app you'd like Impulse Mirror to support. We'll let you know on the home screen when it's available.")
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
                .padding(.horizontal, Tokens.gutter)

            TextField("App name", text: $name)
                .font(.amBody)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { if isValid { send() } }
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
                PrimaryAction("Send") { send() }
                    .disabled(!isValid)
            }
        }
    }

    private var isValid: Bool { AppRequest.normalize(name) != nil }

    private func send() {
        guard let (outcome, mail) = AppRequest.resolve(name) else { return }
        guard let mail else {
            // Already in the catalog: answered here, no email.
            phase = .answered(outcome)
            return
        }
        if case .onWishlist = outcome {
            // Say we already know, then let them decide. Sending is still worth
            // offering: a wishlist request is a vote on a queue that exists.
            phase = .answered(outcome)
            return
        }
        open(mail)
    }

    /// Hand the draft to Mail, and latch the name only once the system confirms
    /// it opened. A device with no mail client reports `false` here, which is
    /// the one failure this feature can still have.
    private func open(_ mail: URL) {
        let requested = name
        openURL(mail) { opened in
            if opened {
                AppRequest.didOpenComposer(for: requested)
                onDismiss()
            } else {
                AppRequest.recordNoMailClient()
                phase = .answered(.noMailClient)
            }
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
                if case .onWishlist = outcome {
                    SecondaryAction("Done") { onDismiss() }
                    PrimaryAction("Send anyway") {
                        if let mail = AppRequest.mailURL(for: name) { open(mail) }
                    }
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
            return "\(name) is on our wishlist too. We haven't found a working link for it yet."
        case .received:
            // Unreachable in practice: this branch opens Mail rather than
            // rendering. Kept exhaustive so a future case cannot go unhandled.
            return "Thanks. Send the email we've drafted and we'll take it from there."
        case .noMailClient:
            return "This device has no mail account set up, so we couldn't open a draft. You can email us at \(BugReport.supportAddress)."
        }
    }
}

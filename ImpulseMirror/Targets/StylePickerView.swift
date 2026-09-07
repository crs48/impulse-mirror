import SwiftUI

/// "Choose a Mirror Style" (0088) — one preview at the top that changes, the
/// three names under it, and the description below.
///
/// The shape is iOS's own Display As picker, and it arrived by rejection: an
/// earlier draft put a small drawing on each of three rows, and three pictures
/// at 46pt compete instead of comparing (Ananta, 2026-09-07). One drawing, one
/// sentence, and the names between them.
///
/// **Picking commits nothing.** That is not a stylistic choice, it falls out
/// of where the permission sentence lives: it is the tail of Minimal's own
/// description, so it only appears once Minimal is picked — which means the
/// tap that reveals it must not also be the tap that asks. The button commits,
/// and the button is what fires the request.
///
/// **A refusal keeps the user here** (Ananta, verbatim: "if they don't grant
/// the permission, then we just never leave the screen"). No silent fallback
/// to another style and no reverting behind their back: turn notifications on,
/// or pick another name. Both are one tap away.
struct StylePickerView: View {
    /// The app this is about, for the description's sentences.
    let app: String
    /// What the mirror is set to now. The picker opens on it and, if the user
    /// backs out, it is what stands.
    let current: MirrorStyle
    /// The button's title: "Continue" inside onboarding, "Done" everywhere
    /// else. Both commit; the word is the only difference.
    var commitTitle: String = "Done"
    /// Onboarding draws its own header; a pushed screen wears the navigation
    /// bar's title instead and skips it.
    var showsHeader: Bool = false
    /// Called with the committed style. Never called with `.notification`
    /// unless this device has actually allowed notifications.
    var onCommit: (MirrorStyle) -> Void

    @State private var picked: MirrorStyle
    /// Set when the ask came back no, or when the device was already denied.
    /// Cleared by picking anything else, because the sentence is about
    /// Minimal and stops being true the moment Minimal is not the pick.
    @State private var refused = false
    @State private var asking = false
    /// Read once on appear and after every ask, so the permission sentence
    /// disappears on a device that has already said yes.
    @State private var notificationsAllowed = NotificationAccess.allowed

    @Environment(\.openURL) private var openURL

    init(app: String, current: MirrorStyle, commitTitle: String = "Done",
         showsHeader: Bool = false, onCommit: @escaping (MirrorStyle) -> Void) {
        self.app = app
        self.current = current
        self.commitTitle = commitTitle
        self.showsHeader = showsHeader
        self.onCommit = onCommit
        _picked = State(initialValue: current)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if showsHeader {
                    OnboardingScreenHeader(title: "Choose a Mirror Style",
                                           subtitle: "You can change it any time.")
                }

                // No card (Ananta): the preview and the names sit on the
                // page's own ground, the way the carousel's art does.
                MirrorStyleArt(style: picked)
                    .frame(maxWidth: .infinity)
                    .padding(.top, showsHeader ? OnboardingScreenHeader.toContent : Tokens.Space.l)
                    .motion(Motion.response, value: picked)

                chips
                    .padding(.top, Tokens.Space.l)

                Text(picked.blurb(app: app, notificationsAllowed: notificationsAllowed))
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, Tokens.Space.l)

                if refused && picked == .notification {
                    refusedNote.padding(.top, Tokens.Space.m)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, showsHeader ? OnboardingLayout.topInset : Tokens.Space.m)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                PrimaryAction(commitTitle) { commit() }
                    .disabled(asking)
            }
        }
        .task { notificationsAllowed = await refreshAccess() }
    }

    private var chips: some View {
        // Wraps rather than scrolls: three short words fit one line at every
        // ordinary text size, and wrapping is the honest failure at the
        // largest ones.
        HStack(spacing: Tokens.Space.s) {
            ForEach(MirrorStyle.allCases, id: \.self) { style in
                Chip(style.label, isSelected: picked == style) {
                    guard picked != style else { return }
                    // Picking is free. It changes the drawing and the
                    // sentence, and nothing else — see the type's note.
                    withAnimation(Motion.response) {
                        picked = style
                        refused = false
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var refusedNote: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            Text("Notifications are off. Turn them on in Settings to use \(MirrorStyle.notification.label).")
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            SecondaryAction("Open Settings") {
                #if os(iOS)
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                #endif
            }
        }
        .padding(Tokens.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Tokens.bannerRadius, style: .continuous)
                .fill(Tokens.chip)
        )
    }

    /// The commit. Everything but Minimal is free; Minimal asks first.
    private func commit() {
        guard picked == .notification else {
            onCommit(picked)
            return
        }
        guard !notificationsAllowed else {
            onCommit(picked)
            return
        }
        #if os(iOS)
        asking = true
        Task {
            let granted = await NotificationAccess.requestAlertDelivery()
            asking = false
            notificationsAllowed = granted
            if granted {
                onCommit(picked)
            } else {
                // The dead-end case, handled rather than discovered: on a
                // device that has already denied, `requestAlertDelivery`
                // returns false without showing anything at all. Without this
                // note the button would look broken.
                withAnimation(Motion.response) { refused = true }
            }
        }
        #else
        // The Mac collapses Minimal onto the panel (0088), so there is no
        // permission to ask for and nothing to refuse.
        onCommit(picked)
        #endif
    }

    private func refreshAccess() async -> Bool {
        #if os(iOS)
        return await NotificationAccess.refresh()
        #else
        return NotificationAccess.allowed
        #endif
    }
}

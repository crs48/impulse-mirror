import SwiftUI

/// "Choose a Mirror Style" (0090) — one preview at the top that changes, the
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
    /// Whether committing pops this screen.
    ///
    /// True for every pushed use — from a mirror, from the styles panel —
    /// where the button is the end of the errand and leaving it on screen
    /// makes a working Done look broken (device, 2026-09-07: "nothing happens
    /// when I push done"). False in onboarding, where `onCommit` advances the
    /// flow and this view is a step rather than a presentation: calling
    /// `dismiss` there would be asking a view that was never presented to
    /// un-present itself.
    var dismissesOnCommit: Bool = true
    /// Called with the committed style. Never called with `.notification`
    /// unless this device has actually allowed notifications.
    var onCommit: (MirrorStyle) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var picked: MirrorStyle
    /// Set when the ask came back no, or when the device was already denied.
    /// Cleared by picking anything else, because the sentence is about
    /// Minimal and stops being true the moment Minimal is not the pick.
    @State private var refused = false
    @State private var asking = false
    /// Watched, not cached (device, 2026-09-07): returning from iOS Settings
    /// with notifications newly on is a scene activation, not an appearance,
    /// so a value read once in `.task` left the warning on screen after the
    /// thing it warned about was fixed.
    @State private var access = NotificationState.shared

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(app: String, current: MirrorStyle, commitTitle: String = "Done",
         showsHeader: Bool = false, dismissesOnCommit: Bool = true,
         onCommit: @escaping (MirrorStyle) -> Void) {
        self.app = app
        self.current = current
        self.commitTitle = commitTitle
        self.showsHeader = showsHeader
        self.dismissesOnCommit = dismissesOnCommit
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
                // Cross-faded rather than swapped (Ananta, 2026-09-07). The
                // `.id` is what makes it a transition at all: without it
                // SwiftUI reuses the view and the drawing jumps between three
                // shapes that share no geometry. The chips deliberately do
                // NOT fade — `Chip`'s own rule is a flat fill with a hard
                // edge and no fade between its two states — so the motion is
                // all in the two things that are actually being replaced.
                MirrorStyleArt(style: picked)
                    .id(picked)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity)
                    .padding(.top, showsHeader ? OnboardingScreenHeader.toContent : Tokens.Space.l)

                chips
                    .padding(.top, Tokens.Space.l)

                VStack(alignment: .leading, spacing: Tokens.Space.s) {
                    Text(picked.blurb(app: app))
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // Its own line (Ananta): the sentence that is about to
                    // cost a system prompt should not be the tail of a
                    // paragraph. Primary ink, because it is the one line here
                    // the reader has to take in before pressing the button.
                    // Suppressed while the refused note is up: that one says
                    // the same thing and carries the way to fix it.
                    if !refused,
                       let note = picked.permissionNote(notificationsAllowed: access.allowed) {
                        Text(note)
                            .font(.amBody)
                            .foregroundStyle(Tokens.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .id(picked)
                .transition(.opacity)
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
        .task {
            await access.refresh()
            // Arriving on a mirror that is set to Minimal on a phone which has
            // already refused (0090, Ananta): show the actionable note at
            // once. The prompt cannot be raised again on a denied device, so
            // the ordinary "you'll need to allow" sentence would be an
            // instruction with no way to follow it, and the button that fixes
            // it would sit one dead-feeling tap away.
            if picked == .notification && !access.allowed && NotificationAccess.hasAsked {
                refused = true
            }
        }
        // The state this screen is about can change while the user is away in
        // iOS Settings, which is the whole point of the Open Settings button
        // above. When it does, the note that sent them there goes.
        .onChange(of: access.allowed) { _, allowed in
            if allowed { withAnimation(reduceMotion ? nil : Motion.response) { refused = false } }
        }
    }

    private var chips: some View {
        // Centred under the drawing, not left-aligned against it (Ananta,
        // 2026-09-07: "they looked a bit lopsided"). The three labels are
        // different lengths, so a row pinned to the gutter under a centred
        // phone reads as a mistake rather than as a set.
        //
        // Sized to their labels, not stretched to thirds: `Chip`'s own rule,
        // and equal-width capsules would give "Silent" a lot of empty capsule
        // to sit in.
        //
        // Wraps rather than scrolls: three short words fit one line at every
        // ordinary text size, and wrapping is the honest failure at the
        // largest ones.
        HStack(spacing: Tokens.Space.s) {
            ForEach(MirrorStyle.allCases, id: \.self) { style in
                Chip(style.label, isSelected: picked == style) {
                    guard picked != style else { return }
                    // Picking is free. It changes the drawing and the
                    // sentence, and nothing else — see the type's note.
                    withAnimation(reduceMotion ? nil : Motion.transition) {
                        picked = style
                        refused = false
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The note sits on `Tokens.chip`, and everything in it is therefore
    /// `onChip` ink (device, 2026-09-07 — "error message looks bad and
    /// illegible").
    ///
    /// The trap is the one `Chip` already documents: the sand does NOT darken
    /// at night, so `textPrimary`, which inverts to bone, is light ink on a
    /// light card. Shipped that way this read as a blank sand block at night
    /// with a ghost of a sentence on it, and its Open Settings button — the
    /// one way out of the state the note is about — was invisible entirely.
    private var refusedNote: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            Text("Notifications are off. Turn them on in Settings to use \(MirrorStyle.notification.label).")
                .font(.amBody)
                .foregroundStyle(Tokens.onChip)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                #if os(iOS)
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                #endif
            } label: {
                Text("Open Settings")
                    .font(.amAction)
                    .foregroundStyle(Tokens.onChip)
                    .padding(.horizontal, Tokens.Space.l)
                    .frame(height: Tokens.secondaryHeight)
                    .overlay(
                        Capsule().strokeBorder(Tokens.outlineOnChip,
                                               lineWidth: Tokens.outlineWidth)
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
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
            finish()
            return
        }
        guard !access.allowed else {
            finish()
            return
        }
        #if os(iOS)
        asking = true
        Task {
            let granted = await NotificationAccess.requestAlertDelivery()
            asking = false
            access.note(granted)
            if granted {
                finish()
            } else {
                // The dead-end case, handled rather than discovered: on a
                // device that has already denied, `requestAlertDelivery`
                // returns false without showing anything at all. Without this
                // note the button would look broken.
                withAnimation(reduceMotion ? nil : Motion.response) { refused = true }
            }
        }
        #else
        // The Mac collapses Minimal onto the panel (0090), so there is no
        // permission to ask for and nothing to refuse.
        onCommit(picked)
        #endif
    }

    /// Write it, then leave. Both halves matter: a Done that writes without
    /// leaving looks like it did nothing, and a Done that leaves without
    /// writing is worse.
    private func finish() {
        onCommit(picked)
        if dismissesOnCommit { dismiss() }
    }

}

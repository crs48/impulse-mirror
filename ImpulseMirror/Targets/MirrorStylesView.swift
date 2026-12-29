import SwiftUI
import SwiftData

/// Settings → Mirrors → **Mirror styles** (0090): every mirror that asks by
/// itself, and how.
///
/// A list, not a matrix. One row per mirror with its style as the trailing
/// value, tap to change. No "set all to" action in v1: with five
/// mirrors it saves nothing, and it is the kind of control that produces an
/// unrecoverable oops.
struct MirrorStylesView: View {
    @Environment(\.modelContext) private var ctx
    /// Watched rather than read: the marks below have to clear when the user
    /// turns notifications on and comes back (0090).
    @State private var access = NotificationState.shared

    /// A manual fetch, NOT `@Query` — and this is not a preference.
    ///
    /// A `@Query` over the same model in a pushed child while an ancestor
    /// holds one **hangs the app**, and this screen is exactly that shape:
    /// the home screen queries `Target`, Settings is presented over it, and
    /// this is pushed inside Settings. Shipped as a `@Query` and it froze on
    /// open, first time it was tapped (device, 2026-09-07).
    ///
    /// The cost is refreshing by hand. It is small: the rows read
    /// `target.mirrorStyle` off `@Model` objects, which are observable, so a
    /// style changed on the pushed picker updates its row with no reload at
    /// all. The reload is for the set itself — a mirror added or removed
    /// while this screen sat in the stack — and for `NotificationAccess`,
    /// which is UserDefaults and observes nothing.
    @State private var targets: [Target] = []
    /// Said instead of the list when it is empty, because an empty list no
    /// longer means there are no mirrors (0094).
    @State private var emptyNote = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if targets.isEmpty {
                    Text(emptyNote)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .padding(.top, Tokens.Space.l)
                } else {
                    Card {
                        ForEach(Array(targets.enumerated()), id: \.element.id) { index, target in
                            NavigationLink {
                                MirrorStylePicker(target: target)
                            } label: {
                                AppRow(name: target.displayName,
                                       detail: target.mirrorStyle.label,
                                       detailSymbol: needsAttention(target)
                                           ? "exclamationmark.circle" : nil,
                                       detailSymbolLabel: "Notifications are off")
                            }
                            .buttonStyle(.plain)
                            if index < targets.count - 1 {
                                CardDivider(inset: Tokens.rowDividerInset)
                            }
                        }
                    }
                    .padding(.top, Tokens.Space.m)

                    // The one place the two axes are named together, and it
                    // says which wins rather than restating what pause does
                    // (Ananta, 2026-09-07). The pause drawer already explains
                    // itself; what this list has to answer is what happens
                    // when both are set, and the answer is that pause is on
                    // top of a style, never a replacement for one.
                    Text("If pause is enabled, it will override style settings.")
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Tokens.Space.xs)
                        .padding(.top, Tokens.Space.m)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .navigationTitle("Mirror Styles")
        .inlineNavigationTitle()
        // `onAppear` alone: it covers the first appearance AND every return
        // from the pushed picker, which is the only reason a second hook was
        // ever added (review, 2026-09-07 — the pair fetched twice on open).
        .onAppear { reload() }
    }

    private func reload() {
        // `TargetStore.tracked()` is this exact descriptor, and it reads the
        // same container the environment context does.
        let tracked = TargetStore.shared.tracked()
        // A mirror that only asks when it is tapped has nothing to choose
        // between (0094). It joins the list once an automation has fired.
        targets = tracked.filter { !AutomationVerification.isByHandOnly($0) }
        emptyNote = tracked.isEmpty ? "You have no mirrors yet."
                                    : CustomMirrorCopy.noStylesYet
    }

    /// A mirror set to Minimal on a device that has since turned notifications
    /// off shows the mark **in place of** its style, exactly as the home shows
    /// it in place of a count for a mirror whose automation is not built yet
    /// (Ananta, 2026-09-07). `AppRow` renders `detailSymbol` instead of
    /// `detail`, which is the behaviour wanted here: a row is not the place to
    /// explain, only to say that something wants attention.
    ///
    /// The style itself is not lost, and this is why the list can afford the
    /// mark: opening the row lands on a picker already set to Minimal, with
    /// the sentence saying what it needs and a way to Settings. The list
    /// flags, the screen explains.
    private func needsAttention(_ target: Target) -> Bool {
        target.mirrorStyle.isMuted(notificationsAllowed: access.allowed)
    }

}

/// The pushed picker for one mirror, in one place: the styles list and the
/// row below build the same destination, and it carries the write.
struct MirrorStylePicker: View {
    let target: Target
    @Environment(\.modelContext) private var ctx

    var body: some View {
        StylePickerView(app: target.displayName, current: target.mirrorStyle,
                        opensApp: !target.isCustom) { style in
            MirrorStyleWriter.apply(style, to: target, in: ctx)
        }
        .navigationTitle("Mirror Style")
        .inlineNavigationTitle()
    }
}

/// Writing a style, in one place (0090) — because it is never only a field.
///
/// Moving a mirror OFF Minimal has to sweep any question already delivered
/// for it: a card sitting in Notification Center is still answerable, and its
/// reply would write words for a style the user has just turned off.
enum MirrorStyleWriter {
    @MainActor
    static func apply(_ style: MirrorStyle, to target: Target, in ctx: ModelContext) {
        guard target.mirrorStyle != style else { return }
        let wasNotification = target.mirrorStyle == .notification
        target.mirrorStyle = style
        ctx.saveRecordingFailure()
        #if os(iOS)
        if wasNotification {
            OpenReflectNotice.clearPending(targetId: target.id)
        }
        #endif
    }
}

/// The row that opens the picker from a mirror's own screen.
///
/// It was also on the add-a-mirror sheet's setup guide (0090) until
/// 2026-09-08, when the style became that flow's own first step
/// (`AddMirrorFlow`): a setting sitting between two instruction steps read as
/// belonging to neither.
struct MirrorStyleRow: View {
    let target: Target
    @Environment(\.modelContext) private var ctx

    var body: some View {
        NavigationLink {
            MirrorStylePicker(target: target)
        } label: {
            HStack(spacing: Tokens.Space.m) {
                Text("Mirror style")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer(minLength: Tokens.Space.s)
                Text(target.mirrorStyle.label)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                Image(systemName: "chevron.right")
                    .font(.amCaption.weight(.semibold))
                    .foregroundStyle(Tokens.textTertiary)
            }
            .padding(.horizontal, Tokens.Space.m)
            .frame(minHeight: Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

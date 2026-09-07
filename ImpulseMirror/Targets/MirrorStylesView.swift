import SwiftUI
import SwiftData

/// Settings → Mirrors → **Mirror styles** (0088): every mirror, and how each
/// one asks.
///
/// A list, not a matrix. One row per tracked mirror with its style as the
/// trailing value, tap to change. No "set all to" action in v1: with five
/// mirrors it saves nothing, and it is the kind of control that produces an
/// unrecoverable oops.
struct MirrorStylesView: View {
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<Target> { $0.isTracked },
           sort: \Target.sortOrder) private var targets: [Target]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if targets.isEmpty {
                    Text("You have no mirrors yet.")
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .padding(.top, Tokens.Space.l)
                } else {
                    Card {
                        ForEach(Array(targets.enumerated()), id: \.element.id) { index, target in
                            NavigationLink {
                                stylePicker(for: target)
                            } label: {
                                AppRow(name: target.displayName,
                                       detail: detail(for: target))
                            }
                            .buttonStyle(.plain)
                            if index < targets.count - 1 {
                                CardDivider(inset: Tokens.rowDividerInset)
                            }
                        }
                    }
                    .padding(.top, Tokens.Space.m)

                    // The one place the two axes are named together. A user
                    // who has set everything to Silent may reasonably think
                    // pause no longer applies to them; it does.
                    Text("Pausing stops every mirror from asking, whatever its style. "
                         + "They all keep counting.")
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
    }

    /// A mirror set to Minimal on a device that has since turned notifications
    /// off is *behaving* as Silent, and the row says the truth about now
    /// rather than the truth about the setting.
    private func detail(for target: Target) -> String {
        let style = target.mirrorStyle
        if style == .notification && !NotificationAccess.allowed {
            return MirrorStyle.count.label
        }
        return style.label
    }

    @ViewBuilder
    private func stylePicker(for target: Target) -> some View {
        StylePickerView(app: target.displayName, current: target.mirrorStyle) { style in
            MirrorStyleWriter.apply(style, to: target, in: ctx)
        }
        .navigationTitle("Mirror Style")
        .inlineNavigationTitle()
    }
}

/// Writing a style, in one place (0088) — because it is never only a field.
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

/// The row that opens the picker, on a mirror's own screen and in the
/// add-a-mirror sheet. One component so the two say the same thing.
struct MirrorStyleRow: View {
    let target: Target
    @Environment(\.modelContext) private var ctx

    var body: some View {
        NavigationLink {
            StylePickerView(app: target.displayName, current: target.mirrorStyle) { style in
                MirrorStyleWriter.apply(style, to: target, in: ctx)
            }
            .navigationTitle("Mirror Style")
            .inlineNavigationTitle()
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

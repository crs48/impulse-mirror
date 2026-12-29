import SwiftUI

/// The removal drawer (0076). Sibling of `PauseOptionsSheet` by deliberate
/// choice: the two per-app acts reachable from a mirror should not arrive in
/// two different kinds of container.
///
/// It replaced a `confirmationDialog`, which on iOS 26 renders as a popover
/// anchored to the button that opened it — roughly 260pt wide, so every line of
/// the list wrapped three ways, and the cancel affordance was nowhere on
/// screen. A dialog is the right shape for one sentence and two verbs; this is
/// four statements, and four statements want a surface.
///
/// Removal is stated as a list because it changes several things at once
/// (Ananta). A paragraph makes the reader assemble them; a list hands them over.
struct RemoveMirrorSheet: View {
    let target: Target
    /// Drops the "history is kept" line for an app that never had any:
    /// reassuring someone about history they never made reads as a warning
    /// about nothing.
    var hasHistory: Bool
    /// Called on confirm. The host performs the removal after this sheet has
    /// fully dismissed — see `MirrorView`'s `onDismiss` — so the pop back to the
    /// home never races the drawer's own dismissal.
    var onRemove: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var contentHeight: CGFloat = 420

    private var app: String { target.displayName }

    private var terms: [String] {
        var lines = ["\(app) will be removed from your dashboard",
                     "No more reflections or tracking going forward"]
        if hasHistory { lines.append("Your history will not be deleted") }
        // A mirror they named leaves the add screen too, so there is no row to
        // turn back on (0094).
        lines.append(target.isCustom ? CustomMirrorCopy.removalUndo
                                     : "You can turn it back on at any time")
        return lines
    }

    var body: some View {
        ScrollView {
            content
                .padding(.horizontal)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    contentHeight = $0
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .drawerChrome()
        .compatDetents([.height(contentHeight)])
        .macSheetFrame()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                Text("Remove the \(MirrorName.afterArticle(app)) mirror?")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 48)   // clear of the ✕, for a long app name
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Tokens.surfaceRaised))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel")
                }
            }
            .padding(.top, 22)
            .padding(.bottom, 2)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(terms, id: \.self) { term in
                    // Bullet and text as separate views, not one string with a
                    // leading "• ": a wrapped line has to align under the words,
                    // not under the bullet.
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\u{2022}")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Tokens.textSecondary)
                        Text(term)
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Tokens.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Tokens.surfaceRaised)
            )

            // The one verb, in the presets' card treatment so it reads as the
            // drawer's action rather than as a link under it.
            Button { onRemove(); dismiss() } label: {
                Text("Remove Mirror")
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Color.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Tokens.surfaceRaised)
            )
        }
    }
}

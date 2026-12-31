import SwiftUI

/// What a mirror of the person's own adds to the "This mirror" card on its page
/// (0094): a way to connect it to an app, for as long as none has been seen, and
/// its name.
struct CustomMirrorRows: View {
    let target: Target
    var onConnect: () -> Void

    private var byHandOnly: Bool { AutomationVerification.isByHandOnly(target) }

    var body: some View {
        VStack(spacing: 0) {
            // The Mac has no Shortcuts automations to connect one with, so its
            // name is all this card has there.
            #if os(iOS)
            if byHandOnly {
                Button(action: onConnect) { connectRow }
                    .buttonStyle(.plain)
            }
            CardDivider(inset: Tokens.Space.m)
            #endif
            NavigationLink { RenameMirrorView(target: target) } label: { nameRow }
                .buttonStyle(.plain)
        }
    }

    /// No chevron: that means a push in this app, and this presents.
    private var connectRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CustomMirrorCopy.connectAction)
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
            Text(CustomMirrorCopy.connectRowNote(target.displayName, style: target.mirrorStyle))
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Tokens.Space.m)
        .padding(.vertical, Tokens.Space.s)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }

    /// `MirrorStyleRow`'s shape: what it is, what it is now, and a way in. One
    /// line where that fits. Where it does not, for a long name or at the largest
    /// text sizes, the name goes underneath: side by side they broke mid-word.
    private var nameRow: some View {
        HStack(spacing: Tokens.Space.m) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Tokens.Space.m) {
                    nameTitle
                    Spacer(minLength: Tokens.Space.s)
                    nameNow
                }
                VStack(alignment: .leading, spacing: 2) {
                    nameTitle
                    nameNow
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Image(systemName: "chevron.right")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textTertiary)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, Tokens.Space.m)
        .padding(.vertical, Tokens.Space.s)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }

    private var nameTitle: some View {
        Text(CustomMirrorCopy.nameRow)
            .font(.amBody)
            .foregroundStyle(Tokens.textPrimary)
    }

    private var nameNow: some View {
        Text(target.displayName)
            .font(.amBody)
            .foregroundStyle(Tokens.textSecondary)
    }
}

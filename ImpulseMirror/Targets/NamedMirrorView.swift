import SwiftUI

/// What a mirror of your own is for, said once it has a name (0094).
///
/// It covers both uses, because we cannot tell a console game from an app we
/// never listed. Tapping it is the whole of the first, so Done is the answer
/// most people need. Connecting is for the second, and the catch in it is told
/// here, before anyone builds an automation: we cannot send them back.
struct NamedMirrorView: View {
    let target: Target
    var onConnect: () -> Void
    /// Only for a mirror that was on the list before this opened.
    var onUntrack: (() -> Void)?
    var onDone: () -> Void

    @State private var confirmingRemoval = false
    @State private var pendingRemoval = false

    private var name: String { target.displayName }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StatHeadline(CustomMirrorCopy.added(name))

                section(CustomMirrorCopy.byHandTitle, CustomMirrorCopy.byHandNote(name))
                // The Mac watches the apps you open and has no Shortcuts
                // automations, so there is nothing to connect one of these to.
                #if os(iOS)
                section(CustomMirrorCopy.connectTitle,
                        CustomMirrorCopy.connectNote(name, style: target.mirrorStyle))
                #endif

                if onUntrack != nil {
                    DestructiveAction("Remove Mirror") { confirmingRemoval = true }
                        .accessibilityHint(CustomMirrorCopy.removeHint(name))
                        .padding(.top, Tokens.Space.xl)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, Tokens.Space.m)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                #if os(iOS)
                SecondaryAction(CustomMirrorCopy.connectAction, action: onConnect)
                #endif
                PrimaryAction("Done", action: onDone)
            }
            .actionGround()
        }
        .navigationTitle(name)
        .inlineNavigationTitle()
        .removalConfirm(target, isPresented: $confirmingRemoval,
                        pending: $pendingRemoval) { onUntrack?() }
    }

    private func section(_ title: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            SectionLabel(title, tone: .strong)
            Text(note)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Tokens.Space.l)
    }
}

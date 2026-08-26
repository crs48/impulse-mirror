import SwiftUI
import SwiftData

/// The one per-app setup surface (0031), reused by onboarding **and** the
/// add-a-mirror flow so they can't drift.
///
/// 0072 moved the teaching itself into `ShortcutSetupGuide` and left this as
/// the add-a-mirror flow's chrome around it. Before that, this screen was a
/// single sentence and an "Open Shortcuts" button while onboarding was about
/// to grow a properly guided version — which is exactly the drift the doc
/// comment above has always warned about. Now there is one walk, and this
/// sheet inherits every improvement to it.
///
/// `onDone` is the host's continue/dismiss — advance onboarding, or dismiss the sheet.
/// `onUntrack` (optional) renders a visible untrack row — the discoverable counterpart
/// to the row swipe in `TrackedAppsView`; hosts that can't untrack (onboarding) omit it.
struct AppSetupView: View {
    let target: Target
    var onDone: () -> Void
    var onUntrack: (() -> Void)? = nil

    // 0084 review — removal is a confirmed act everywhere (0076's one
    // container): the guide's remove row opens the same drawer the mirror
    // screen uses, instead of untracking on a single tap.
    @State private var confirmingRemoval = false
    @State private var pendingRemoval = false

    var body: some View {
        // This host sits inside a NavigationStack whose bar already says
        // "Set Up <App>", so the guide skips its own title and its bar-less
        // top inset.
        ShortcutSetupGuide(target: target, onDone: onDone,
                           onUntrack: onUntrack == nil ? nil : { confirmingRemoval = true },
                           chrome: .underNavigationBar)
            .removalConfirm(app: target.displayName, targetId: target.id,
                            isPresented: $confirmingRemoval,
                            pending: $pendingRemoval) { onUntrack?() }
    }
}

/// The shared confirm-drawer wiring (0076's `RemoveMirrorSheet`), so every
/// removal surface asks first.
private struct RemovalConfirm: ViewModifier {
    let app: String
    let targetId: UUID
    @Binding var isPresented: Bool
    @Binding var pending: Bool
    let perform: () -> Void

    @Environment(\.modelContext) private var ctx

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            if pending {
                pending = false
                perform()
            }
        } content: {
            RemoveMirrorSheet(app: app, hasHistory: hasHistory) {
                pending = true
            }
        }
    }

    /// Every reach, not the counted subset: an app whose only content is
    /// journal reflections still hears "history is kept" (the manual-surface
    /// counting rule is for statistics, not for what removal preserves).
    private var hasHistory: Bool {
        let id = targetId
        var d = FetchDescriptor<Reach>(predicate: #Predicate { $0.target?.id == id })
        d.fetchLimit = 1
        return ((try? ctx.fetchCount(d)) ?? 0) > 0
    }
}

extension View {
    func removalConfirm(app: String, targetId: UUID,
                        isPresented: Binding<Bool>, pending: Binding<Bool>,
                        perform: @escaping () -> Void) -> some View {
        modifier(RemovalConfirm(app: app, targetId: targetId,
                                isPresented: isPresented, pending: pending,
                                perform: perform))
    }
}

/// The working mirror's sheet (0084 device feedback, 2026-08-24). Tapping an
/// already-connected app in the catalog used to reopen the six-step guide,
/// which read as "something here is unfinished". A mirror whose automation
/// has fired needs no instructions: this shows the one fact (it works) and
/// the one act left (remove). `TrackedAppsView` decides between this and the
/// setup cover at tap time, on `AutomationVerification.hasFired`.
struct MirrorManageView: View {
    let target: Target
    /// Renders the shared `UntrackRow`; nil hides it (no current host does).
    var onUntrack: (() -> Void)?

    @State private var confirmingRemoval = false
    @State private var pendingRemoval = false

    private var app: String { target.displayName }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Tokens.Space.s) {
                // The catalog row's "Working" seal, made a sentence. Same
                // system green as there: Tokens is a closed paper/ink system,
                // and this is the OS's own "verified" vocabulary.
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Text("\(app) is connected")
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
            }
            .accessibilityElement(children: .combine)
            Text("Your mirror asks why each time you reach for \(app). "
                 + "Nothing here needs setting up.")
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.xs)
            // The road back (0084 review): `hasFired` cannot see an
            // automation deleted in Shortcuts, so "connected" can be stale —
            // this sheet must never be a dead end away from the guide and
            // its test.
            NavigationLink {
                ShortcutSetupGuide(target: target, onDone: {}, onUntrack: nil,
                                   chrome: .underNavigationBar)
                    .navigationTitle("Set Up \(app)")
                    .inlineNavigationTitle()
            } label: {
                HStack(spacing: Tokens.Space.s) {
                    Text("View setup instructions")
                        .font(.amBody)
                    Image(systemName: "chevron.right")
                        .font(.amCaption.weight(.semibold))
                        .foregroundStyle(Tokens.textTertiary)
                }
                .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.pressable)
            .padding(.top, Tokens.Space.m)
            if onUntrack != nil {
                UntrackRow(app: app, action: { confirmingRemoval = true })
                    .padding(.top, Tokens.Space.xl)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Tokens.gutter)
        .padding(.top, Tokens.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.surface.ignoresSafeArea())
        .removalConfirm(app: app, targetId: target.id,
                        isPresented: $confirmingRemoval,
                        pending: $pendingRemoval) { onUntrack?() }
    }
}

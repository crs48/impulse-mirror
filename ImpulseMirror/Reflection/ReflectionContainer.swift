import SwiftUI
import SwiftData

/// Presents whatever the pending reflection calls for (0031):
/// - `.app` — resolve the id into a `Target` and show its reflection (falls back
///   gracefully if the app was deleted).
/// - `.incompleteSetup` — the per-app action fired with no App selected: explain and
///   point at the fix (no reflection).
struct ReflectionContainer: View {
    let kind: PendingReflection.Kind
    let startedAt: Date
    var surface: String = "appIntent"

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let target = resolvedTarget {
                reflection(for: target)
            } else {
                switch kind {
                case .incompleteSetup:
                    SetupIncompleteView(onClose: finish)
                case .web(let id, let returnURL):
                    // 0033 — Safari-extension hand-off: reflect on the site.
                    if let web = resolvedWebTarget(id) {
                        WebReflectionView(target: web, returnURL: returnURL,
                                          startedAt: startedAt, surface: surface) { finish() }
                    } else {
                        missing
                    }
                case .app:
                    missing
                }
            }
        }
    }

    /// The quick single-question capture — the one reflection surface (0037; the chat
    /// and classic surfaces were retired once this became the committed direction).
    @ViewBuilder
    private func reflection(for target: Target) -> some View {
        QuickReflectionView(target: target, startedAt: startedAt, surface: surface) { finish() }
    }

    private var resolvedTarget: Target? {
        guard case .app(let id) = kind else { return nil }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private func resolvedWebTarget(_ id: UUID) -> WebTarget? {
        var d = FetchDescriptor<WebTarget>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private var missing: some View {
        VStack(spacing: 16) {
            Image(systemName: "questionmark.circle").font(.largeTitle).foregroundStyle(.secondary)
            Text("Couldn't find that app.").font(.system(.headline, design: .rounded))
            Button("Close") { finish() }.buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private func finish() {
        ReflectionRouter.shared.clear()
        dismiss()
    }
}

// MARK: - Demo mode (0082 screen 1c; 0083 WP8)

/// What the funnel hands the reflection surface to run its demo: the pack's
/// prompt (D1 wording), the sticker note, and the two ways out. Deliberately
/// no `ModelContext`, no target id, no completion writes — the type cannot
/// persist anything, which is the quarantine made structural.
struct ReflectionDemo {
    /// The resolved pack's `prompt` — the demo shows what a real intercept
    /// for this app will ask, never a placeholder.
    var prompt: String
    /// The 1c note beside the DEMO badge ("imagine you just tapped {app}").
    var stickerNote: String
    /// "Save & Open {app}": the words (nil when nothing was said) and the
    /// input-method raw value, handed over IN MEMORY for the Saved screen
    /// (1d) to render. They exist nowhere else and die with the funnel.
    var onSave: (String?, String) -> Void
    /// "Skip demo".
    var onSkip: () -> Void
}

/// The demo mirror (0082 1c): the REAL intercept surface — mic, keyboard,
/// guided drawer, all live — in `QuickReflectionView`'s demo mode, over a
/// **transient, never-inserted** `Target` the caller owns. Zero persistence
/// is enforced in the surface itself (`logInterception` and `saveContent`
/// never run in demo mode); this wrapper is the one sanctioned door in.
struct DemoReflectionView: View {
    /// Transient: created with `Target(...)` and NEVER inserted into any
    /// context. The funnel holds it in `@State` so it lives exactly as long
    /// as the demo screen does.
    let target: Target
    let demo: ReflectionDemo

    var body: some View {
        // `onFinish` is unreachable in demo mode — every exit goes through
        // `demo.onSave` / `demo.onSkip` — but the surface requires one.
        QuickReflectionView(target: target, startedAt: Date(),
                            surface: Surface.preview.rawValue,
                            demo: demo) {}
    }
}

/// The per-app action fired with no App selected (0031): the setup is incomplete, so
/// say so and point at the fix. No reflection and no guessing.
///
/// Rebuilt on the design system by 0084 (Ananta: the system `List` looked
/// off-brand, and "tap the action" walked none of the three screens the fix
/// actually crosses). The steps mirror the connect guide's voice; the copy
/// cannot name the app, because a nil-target fire is precisely the fire that
/// does not know its app.
private struct SetupIncompleteView: View {
    var onClose: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("An automation just ran Reflect Before Opening "
                         + "without an app set, so your mirror doesn\u{2019}t "
                         + "know which app you were opening. Three taps fix it.")
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: Tokens.Space.l) {
                        step(1, "Find the automation",
                             "In Shortcuts, go to Automation and open the one "
                             + "for the app you just tried to open.")
                        step(2, "Tap \u{201C}Reflect Before Opening\u{201D}",
                             "It\u{2019}s the card under Do.")
                        step(3, "Set the app",
                             "Tap the light blue App field and choose the same "
                             + "app as the automation\u{2019}s trigger. Tap "
                             + "\u{2713} to save.")
                    }
                    .padding(.top, Tokens.Space.xl)
                }
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Tokens.surface.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                ActionStack {
                    PrimaryAction("Open Shortcuts") {
                        // The Automations tab, not the bare scheme the connect
                        // guide uses: this user has to FIND an automation, and
                        // the tab is where the finding happens.
                        if let url = ShortcutsApp.automationsTab { openURL(url) }
                    }
                }
                .padding(.top, Tokens.Space.s)
                .background(Tokens.surface.ignoresSafeArea())
            }
            // A problem statement, not an invitation (Ananta, 2026-08-24):
            // the user did not ask for this screen, and a cheery title over
            // an interruption hides the one fact it exists to deliver —
            // something is misconfigured.
            .navigationTitle("Setup Incomplete")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { onClose() } }
            }
        }
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Tokens.Space.m) {
            Text("\(number)")
                .font(.amLabel)
                .foregroundStyle(Tokens.onChip)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Tokens.chip))
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                Text(title)
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
                Text(detail)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number). \(title). \(detail)")
    }
}

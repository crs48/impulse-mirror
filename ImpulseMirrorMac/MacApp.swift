#if os(macOS)
import SwiftUI
import SwiftData

/// The macOS entry point (0034). Same shared views and SwiftData store as iOS;
/// what differs is the transport — `MacActivationObserver` (NSWorkspace) instead
/// of Shortcuts automations — and the reflection container: a non-activating
/// floating `ReflectionPanel` instead of `fullScreenCover`, so the reflection
/// appears *over* the just-activated app without stealing its focus.
@main
struct ImpulseMirrorMacApp: App {
    @State private var interception = MacInterception.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup(id: "main") {
            // The study-only home (0083 WP9). A study is device-local (0082),
            // and the Mac cannot purchase or configure one, so this window
            // lives in browse mode: the archive and the sample report.
            HomeView()
                .frame(minWidth: 480, minHeight: 520)
                .task { bootstrap() }
                // The reflection itself presents in ReflectionPanel (never here).
                .onOpenURL { url in DeepLinkRouter.handle(url) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        WebIngest.run()   // 0033 — fold extension droppings into SwiftData
                    }
                }
        }
        .modelContainer(AppDatabase.shared.container)

        // Menu-bar presence: interception state at a glance, plus the toggles that
        // define the agent lifecycle (observer on/off, start at login).
        MenuBarExtra("Impulse Mirror", systemImage: interception.isEnabled ? "eye" : "eye.slash") {
            MacMenuBarContent()
                .modelContainer(AppDatabase.shared.container)
        }
    }

    /// Process-level, not window-level (0054 review): this `.task` fires for
    /// every "main" window instance, and a second window running the sweep
    /// again would delete an export temp file out from under a share sheet
    /// already open in the first.
    @MainActor private static var didBootstrap = false

    @MainActor
    private func bootstrap() {
        guard !Self.didBootstrap else { return }
        Self.didBootstrap = true

        LegacyCleanup.run()   // 0054 — pre-0054 residue sweep
        // 0052 — MetricKit (now that the iOS-only guard is gone) plus the
        // operational and product streams. This matters more here than on iOS: a
        // Developer-ID Mac build gets no Xcode Organizer crash reports at all, so
        // these are the Mac's only crash channels.
        CrashDiagnostics.shared.start()
        CrashReporter.shared.startIfConsented()
        UsageAnalytics.shared.startIfConsented()
        // macOS-only upgrade (0034): push a "rules changed" nudge to the running
        // extension whenever the app republishes — iOS can only be pulled from.
        WebRulesPublisher.onPublish = { MacExtensionMessenger.nudgeRulesChanged() }
        WebIngest.run()               // 0033 — captures, fresh rules
        WebRulesPublisher.publish()   // keep the (Mac) Safari extension's rules fresh
        MacReflectionPresenter.shared.start()
        MacInterception.shared.reconcile()
        LocalBridgeServer.shared.start()   // 0034 — Chromium extensions pair over localhost
        #if DEBUG
        // Validation affordance (0034), same pattern as the iOS preview args:
        // seed TextEdit as a tracked Mac app so the NSWorkspace → panel flow can
        // be exercised end-to-end without clicking through the picker.
        if ProcessInfo.processInfo.arguments.contains("-previewMacTracking"),
           TargetStore.shared.tracked(bundleId: "com.apple.TextEdit") == nil {
            let ctx = AppDatabase.shared.context
            let maxOrder = TargetStore.shared.all().map(\.sortOrder).max() ?? -1
            ctx.insert(Target(displayName: "TextEdit", urlScheme: "",
                              sfSymbol: "macwindow", sortOrder: maxOrder + 1,
                              bundleIdentifier: "com.apple.TextEdit"))
            try? ctx.save()
        }
        #endif
    }
}

/// The menu-bar dropdown: observer + login-item toggles and the app window.
struct MacMenuBarContent: View {
    @State private var interception = MacInterception.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Toggle("Intercept app opens", isOn: Binding(
            get: { interception.isEnabled },
            set: { interception.setEnabled($0) }
        ))
        Toggle("Start at login", isOn: Binding(
            get: { interception.launchesAtLogin },
            set: { interception.setLaunchesAtLogin($0) }
        ))
        Divider()
        Button("Open Impulse Mirror") {
            NSApp.activate()
            openWindow(id: "main")   // WindowGroup default id fallback below
        }
        // Chromium pairing (0034): the code the user pastes into the Chrome/Arc/
        // Edge extension popup so it can sync through the localhost bridge.
        Button("Copy browser pairing code") { LocalBridgeServer.copyPairingCode() }
        Divider()
        Button("Quit Impulse Mirror") { NSApp.terminate(nil) }
    }
}
#endif

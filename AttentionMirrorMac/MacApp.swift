#if os(macOS)
import SwiftUI
import SwiftData
import UserNotifications

/// The macOS entry point (0034). Same shared views and SwiftData store as iOS;
/// what differs is the transport — `MacActivationObserver` (NSWorkspace) instead
/// of Shortcuts automations — and the reflection container: a non-activating
/// floating `ReflectionPanel` instead of `fullScreenCover`, so the reflection
/// appears *over* the just-activated app without stealing its focus.
@main
struct AttentionMirrorMacApp: App {
    @State private var checkInRouter = CheckInRouter.shared
    @State private var harnessRouter = HarnessRouter.shared
    @State private var interception = MacInterception.shared

    var body: some Scene {
        WindowGroup(id: "main") {
            TargetsListView()
                .frame(minWidth: 480, minHeight: 520)
                .task { bootstrap() }
                // The reflection itself presents in ReflectionPanel (never here);
                // check-ins and the harness decompress screen ride the main window.
                .sheet(item: $checkInRouter.pending) { pending in
                    CheckInView(item: pending.item) { checkInRouter.clear() }
                }
                .sheet(item: $harnessRouter.pending) { pending in
                    DecompressView(pending: pending) { harnessRouter.clear() }
                }
                .onOpenURL { url in DeepLinkRouter.handle(url) }
        }
        .modelContainer(AppDatabase.shared.container)

        // Menu-bar presence: interception state at a glance, plus the toggles that
        // define the agent lifecycle (observer on/off, start at login).
        MenuBarExtra("Attention Mirror", systemImage: interception.isEnabled ? "eye" : "eye.slash") {
            MacMenuBarContent()
                .modelContainer(AppDatabase.shared.container)
        }
    }

    @MainActor
    private func bootstrap() {
        UNUserNotificationCenter.current().delegate = CheckInNotificationDelegate.shared
        HarnessScheduler.registerCategory()
        HarnessScheduler.reconcileExpired()
        SeedData.installIfNeeded(AppDatabase.shared.context)
        WebIngest.run()               // 0033 — captures, visit slices, fresh rules
        WebRulesPublisher.publish()   // keep the (Mac) Safari extension's rules fresh
        MacReflectionPresenter.shared.start()
        MacInterception.shared.reconcile()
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
        Button("Open Attention Mirror") {
            NSApp.activate()
            openWindow(id: "main")   // WindowGroup default id fallback below
        }
        Divider()
        Button("Quit Attention Mirror") { NSApp.terminate(nil) }
    }
}
#endif

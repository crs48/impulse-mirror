#if os(macOS)
import AppKit
import SwiftUI

/// The macOS reflection container (0034): a **non-activating floating panel**
/// that hosts the shared `ReflectionContainer` SwiftUI tree above the target
/// app's windows. It never activates Impulse Mirror — so we neither fight
/// macOS 14+ cooperative activation nor yank the user out of the app they
/// opened — but it still takes keyboard input via `makeKey()`.
@MainActor
final class ReflectionPanel: NSPanel {
    static let shared = ReflectionPanel.make()

    /// The pending reflection currently on screen, so present() is idempotent.
    private var presentedId: UUID?

    static func make() -> ReflectionPanel {
        let panel = ReflectionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
            styleMask: [.nonactivatingPanel, .titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: true)
        panel.level = .floating                      // above normal app windows
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false              // stays up while the target is active
        panel.isReleasedWhenClosed = false           // reused across reflections
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.title = "Reflection"
        return panel
    }

    func present(_ pending: PendingReflection) {
        guard presentedId != pending.id else { return }
        presentedId = pending.id
        contentView = NSHostingView(rootView:
            ReflectionContainer(kind: pending.kind,
                                startedAt: pending.startedAt,
                                surface: pending.surface,
                                adoptedReachId: pending.reachId)   // 0094
                .frame(minWidth: 520, minHeight: 680)
                .modelContainer(AppDatabase.shared.container)
        )
        center()
        orderFrontRegardless()                       // front WITHOUT activating us
        makeKey()                                    // typing works, focus stays honest
    }

    func dismissReflection() {
        guard presentedId != nil else { return }
        presentedId = nil
        contentView = nil                            // tear down the SwiftUI tree
        orderOut(nil)
    }

    /// The user closed the panel with its ✕, the only close button a reflection
    /// has since 0094. Clearing the router round-trips back into
    /// dismissReflection().
    override func close() {
        presentedId = nil
        contentView = nil
        ReflectionRouter.shared.closeFromPanel()
        super.close()
    }
}

/// Bridges `ReflectionRouter.pending` (which iOS binds to a `fullScreenCover`)
/// to the panel: present on set, dismiss on clear. Observation-tracking loop —
/// no Combine, same `@Observable` the router already is.
@MainActor
final class MacReflectionPresenter {
    static let shared = MacReflectionPresenter()
    private init() {}

    private var started = false

    func start() {
        guard !started else { return }
        started = true
        observe()
    }

    private func observe() {
        withObservationTracking {
            _ = ReflectionRouter.shared.pending
        } onChange: {
            Task { @MainActor in
                self.sync()
                self.observe()   // re-arm: observation tracking is one-shot
            }
        }
        sync()
    }

    private func sync() {
        if let pending = ReflectionRouter.shared.pending {
            // `surface` is provenance ("macAppOpen", "safariExt"), not content, so
            // it is safe to mark public; the target it belongs to is not logged.
            Log.interception.debug(
                "presenting reflection panel: surface=\(pending.surface, privacy: .public)")
            ReflectionPanel.shared.present(pending)
        } else {
            ReflectionPanel.shared.dismissReflection()
        }
    }
}

/// Focus hand-offs after a reflection resolves on the Mac (0034). We cannot
/// hide or quit the target app (sandbox) — "putting it down" means moving the
/// user's attention somewhere better: our mirror window.
@MainActor
enum MacFocus {
    /// Bring Impulse Mirror (the mirror/home window) forward. Best-effort
    /// under cooperative activation; the panel flow works even if declined.
    static func showMirror() {
        NSApp.activate()
        // Surface an existing main window if one exists; SwiftUI keeps the
        // WindowGroup's window around when closed-to-hidden.
        NSApp.windows.first { $0 is NSPanel == false && $0.canBecomeMain }?
            .makeKeyAndOrderFront(nil)
    }
}
#endif

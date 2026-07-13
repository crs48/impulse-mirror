#if os(macOS)
import SafariServices

/// macOS-only Safari-extension plumbing (0034) that iOS structurally cannot
/// have: the app can open Safari's extension-preferences pane directly, and
/// can *push* to a running extension (`dispatchMessage`) instead of waiting
/// for the extension's next pull. Both are best-effort — the pull path (0033)
/// remains the source of truth.
enum MacExtensionMessenger {
    // Derived from the running app's bundle id ($(BUNDLE_ID_PREFIX).app) so it
    // tracks whichever identity built this copy — no per-developer literal to
    // churn (0036). The appex is the app bundle id + ".WebExtension" (the
    // suffix Ananta's team owns; `.WebExt` is Chris's under the shared prefix).
    static let extensionBundleId =
        (Bundle.main.bundleIdentifier ?? "com.attentionmirror.app") + ".WebExtension"

    /// Open Safari → Settings → Extensions at our extension. Replaces iOS's
    /// "here's where to tap in Settings" walkthrough with one button.
    static func openSafariExtensionPreferences() {
        SFSafariApplication.showPreferencesForExtension(withIdentifier: extensionBundleId) { _ in }
    }

    /// Nudge the extension to re-pull rules now (it listens on its native
    /// port; see background.js). Silently a no-op if Safari/extension is off.
    static func nudgeRulesChanged() {
        SFSafariApplication.dispatchMessage(
            withName: "rulesChanged",
            toExtensionWithIdentifier: extensionBundleId,
            userInfo: [:]
        ) { _ in }
    }
}
#endif

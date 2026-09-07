import Foundation

/// Ways into Apple's Shortcuts app (0031, revisited in 0078).
///
/// `automationsTab` deep-links to the Automation tab, and that navigation is
/// destructive: it runs every time, so a user bouncing back mid-setup loses
/// the screen they were on in Shortcuts. `app` is the bare scheme, which
/// should foreground Shortcuts exactly as tapping its icon would — wherever
/// the user left it. Under device test (0078): if the bare scheme preserves
/// the user's place, it wins, since step 1 of the guide now says where the
/// Automation tab is; if it misbehaves, fall back to `automationsTab`.
/// `shortcuts://create-automation` exists but is undocumented.
///
/// Deliberately nothing else here: no `icloud.com/shortcuts` links, no
/// `shortcuts://import-shortcut`. 0090 is the canonical "why not" — share links
/// carry shortcuts, never the personal automation that is our actual setup
/// friction, and our action needs no distribution (App Intents self-register).
enum ShortcutsApp {
    static let app = URL(string: "shortcuts://")
    static let automationsTab = URL(string: "shortcuts://automations")
}

import Foundation

/// Deep links into Apple's Shortcuts app (0031). `automations` opens the Automation
/// tab — the stable path; `shortcuts://create-automation` exists but is undocumented.
///
/// Deliberately nothing else here: no `icloud.com/shortcuts` links, no
/// `shortcuts://import-shortcut`. 0060 is the canonical "why not" — share links
/// carry shortcuts, never the personal automation that is our actual setup
/// friction, and our action needs no distribution (App Intents self-register).
enum ShortcutsApp {
    static let automationsTab = URL(string: "shortcuts://automations")
}

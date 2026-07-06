import Foundation

/// Deep links into Apple's Shortcuts app (0031). `automations` opens the Automation
/// tab — the stable path; `shortcuts://create-automation` exists but is undocumented.
enum ShortcutsApp {
    static let automationsTab = URL(string: "shortcuts://automations")
}

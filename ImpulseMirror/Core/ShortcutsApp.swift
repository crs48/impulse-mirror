import Foundation

/// Ways into Apple's Shortcuts app (0031, revisited in 0078 and 0094).
///
/// `automationsTab` deep-links to the Automation tab, and that navigation is
/// destructive: it runs every time, so a user bouncing back mid-setup loses
/// the screen they were on in Shortcuts. It is for iOS 26 and earlier only:
/// iOS 27 has no such tab, and nobody has found out what the link does there.
/// `app` is the bare scheme, which should foreground Shortcuts exactly as
/// tapping its icon would — wherever the user left it. Under device test
/// (0078): if the bare scheme preserves the user's place, it wins, since step
/// 1 of the guide says where to go from there; if it misbehaves on iOS 26,
/// fall back to `automationsTab`. `shortcuts://create-automation` exists but
/// is undocumented.
///
/// `newShortcut` is the documented link to a new, empty shortcut, which on
/// iOS 27 is where an automation is built (0094). Every open makes another
/// empty one, so step 1 links to it and no button does.
///
/// Deliberately nothing else here: no `icloud.com/shortcuts` links, no
/// `shortcuts://import-shortcut`. 0092 is the canonical "why not": up to iOS
/// 26 a share link carries the shortcut and never the automation, which is our
/// actual setup friction, and our action needs no distribution (App Intents
/// self-register). On iOS 27 a link does carry the automation, switched off
/// (0094); using one is a separate decision.
enum ShortcutsApp {
    static let app = URL(string: "shortcuts://")
    static let automationsTab = URL(string: "shortcuts://automations")
    static let newShortcut = URL(string: "shortcuts://create-shortcut")

    /// For someone who has to FIND an automation they already have: the tab
    /// where they all are, or, without one, the app as they left it (0094).
    static func automations(in version: ShortcutsVersion) -> URL? {
        switch version {
        case .iOS26: automationsTab
        case .iOS27: app
        }
    }
}

/// Which Shortcuts this person has (0094).
///
/// iOS 27 took out the Automation tab and made an automation a block inside an
/// ordinary shortcut, so words and drawings that are right for one version are
/// wrong for the other. iOS 26 is still updated, so both stay. This is the one
/// place that checks: everything that describes Shortcuts' screens asks here.
enum ShortcutsVersion: CaseIterable {
    /// iOS 26 and earlier: automations have a tab of their own.
    case iOS26
    /// iOS 27 and later: an automation is the first block of a shortcut.
    case iOS27

    static var current: ShortcutsVersion {
        choose(systemHasIOS27: systemHasIOS27, arguments: CommandLine.arguments)
    }

    /// Pure, so the choice is tested without an iOS 27 device. In Debug a
    /// launch argument forces either version, so both can be looked at on one
    /// simulator.
    static func choose(systemHasIOS27: Bool, arguments: [String]) -> ShortcutsVersion {
        #if DEBUG
        if arguments.contains("-previewShortcuts27") { return .iOS27 }
        if arguments.contains("-previewShortcuts26") { return .iOS26 }
        #endif
        return systemHasIOS27 ? .iOS27 : .iOS26
    }

    private static var systemHasIOS27: Bool {
        if #available(iOS 27, macOS 27, *) { return true }
        return false
    }
}

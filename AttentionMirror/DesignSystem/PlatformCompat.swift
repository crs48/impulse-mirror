import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Cross-platform shims for iOS-only SwiftUI modifiers (0034), so the shared
/// views compile in the macOS target without scattering `#if os` through every
/// screen. Each helper is the iOS modifier on iOS and the closest macOS
/// equivalent (usually a no-op) on Mac.
extension View {
    /// `navigationBarTitleDisplayMode(.inline)` — macOS has no navigation bar modes.
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        return navigationBarTitleDisplayMode(.inline)
        #else
        return self
        #endif
    }

    /// `fullScreenCover` — macOS has no full-screen covers; a sheet is the
    /// closest shared-view equivalent. The macOS *reflection* never comes
    /// through here — it presents in `ReflectionPanel` (0034) — this shim only
    /// keeps shared secondary flows (e.g. sit-with) compiling.
    func compatFullScreenCover<Item: Identifiable, Content: View>(
        item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        #if os(iOS)
        return fullScreenCover(item: item, content: content)
        #else
        return sheet(item: item, content: content)
        #endif
    }

    func compatFullScreenCover<Content: View>(
        isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        return fullScreenCover(isPresented: isPresented, content: content)
        #else
        return sheet(isPresented: isPresented, content: content)
        #endif
    }

    /// `presentationDetents` — macOS sheets ignore detents; sizing comes from content.
    func compatDetents(_ detents: Set<PresentationDetent>) -> some View {
        #if os(iOS)
        return presentationDetents(detents)
        #else
        return self
        #endif
    }

    /// `textInputAutocapitalization(.never)` — macOS text fields don't autocapitalize.
    func noAutocapitalization() -> some View {
        #if os(iOS)
        return textInputAutocapitalization(.never)
        #else
        return self
        #endif
    }

    /// `.keyboardType(.URL)` — no software keyboard on the Mac.
    func urlKeyboard() -> some View {
        #if os(iOS)
        return keyboardType(.URL)
        #else
        return self
        #endif
    }

    /// `listSectionSpacing` — macOS Lists have no section-spacing control.
    func compatListSectionSpacing(_ spacing: CGFloat) -> some View {
        #if os(iOS)
        return listSectionSpacing(spacing)
        #else
        return self
        #endif
    }

    /// `.listStyle(.insetGrouped)` — macOS falls back to `.inset`.
    func compatInsetGroupedListStyle() -> some View {
        #if os(iOS)
        return listStyle(.insetGrouped)
        #else
        return listStyle(.inset)
        #endif
    }
}

extension ToolbarItemPlacement {
    /// `.topBarLeading` / `.topBarTrailing` are iOS-only.
    static var compatTopBarLeading: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .navigation
        #endif
    }

    static var compatTopBarTrailing: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }

    /// `.bottomBar` is iOS-only; macOS puts the action in the toolbar proper.
    static var compatBottomBar: ToolbarItemPlacement {
        #if os(iOS)
        .bottomBar
        #else
        .automatic
        #endif
    }
}

extension Color {
    /// `Color(.systemBackground)` — UIColor-backed, so it needs a Mac twin.
    static var platformBackground: Color {
        #if os(iOS)
        Color(.systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// `Color(.secondarySystemBackground)` — the card/bubble fill.
    static var platformSecondaryBackground: Color {
        #if os(iOS)
        Color(.secondarySystemBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}

/// Where "open the system settings for this app" lives per platform (0034) —
/// replaces the app's one former `import UIKit` (`UIApplication.openSettingsURLString`).
enum SystemSettingsLink {
    /// A URL that opens this app's notification settings (iOS: the app's
    /// settings page; macOS: the Notifications pane of System Settings).
    static var notificationSettingsURL: URL? {
        #if os(iOS)
        return URL(string: UIApplication.openSettingsURLString)
        #else
        return URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        #endif
    }
}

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

    /// The soft Liquid Glass scroll-edge effect on the bottom edge (OS 26) —
    /// the progressive blur the navigation bar wears at the top, for screens
    /// whose content scrolls beneath a `safeAreaInset` footer. Nothing below
    /// 26: callers keep their own fallback ground there.
    @ViewBuilder
    func softBottomScrollEdge() -> some View {
        if #available(iOS 26, macOS 26, *) {
            scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            self
        }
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

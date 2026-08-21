import SwiftUI

/// The bottom-drawer chrome, shared (0076). Lifted out of `PauseOptionsSheet`
/// when removal grew a drawer of its own: two sheets on one screen that dress
/// themselves separately drift, and that file's own doc comment is a note about
/// exactly that happening to its copy.
///
/// WhatsApp-style: paper backdrop rather than grouped gray (0060), no drag
/// indicator, and a header that carries a circled ✕ instead. macOS has neither
/// concept, so both are no-ops there.
extension View {
    func drawerChrome() -> some View {
        #if os(iOS)
        return self
            .presentationBackground(Tokens.surface)
            .presentationDragIndicator(.hidden)
        #else
        return self
        #endif
    }

    /// macOS sheets size to their content's ideal size, and a ScrollView has
    /// none — give the Mac a sensible fixed frame; a no-op on iOS.
    func macSheetFrame(width: CGFloat = 420, height: CGFloat = 540) -> some View {
        #if os(macOS)
        return frame(width: width, height: height)
        #else
        return self
        #endif
    }
}

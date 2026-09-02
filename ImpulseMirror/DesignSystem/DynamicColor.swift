import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension Color {
    /// A colour that resolves per appearance (0060 phase 5).
    ///
    /// Both values are required. A token with no dark value is exactly the
    /// bug this file exists to prevent, so the type system asks for one
    /// rather than trusting a convention.
    init(light: UInt, dark: UInt,
         lightOpacity: Double = 1, darkOpacity: Double = 1) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(Color(hex: dark, opacity: darkOpacity))
                : UIColor(Color(hex: light, opacity: lightOpacity))
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(Color(hex: dark, opacity: darkOpacity))
                : NSColor(Color(hex: light, opacity: lightOpacity))
        })
        #endif
    }
}

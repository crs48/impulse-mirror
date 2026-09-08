#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Put a string on the clipboard.
///
/// Two callers, which is why it lives here rather than staying private to the
/// review lab it was written for: the lab copies a generated review, and the
/// catalog's request note copies the support address, so a device with no mail
/// client still has a way to reach us (0065).
enum Clipboard {
    static func copy(_ string: String) {
        #if os(iOS)
        UIPasteboard.general.string = string
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }
}

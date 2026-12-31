import Foundation
#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers
#else
import AppKit
#endif

/// Put a string on the clipboard.
///
/// Three callers, which is why it lives here rather than staying private to the
/// review lab it was written for: the lab copies a generated review, the
/// catalog's request note copies the support address, so a device with no mail
/// client still has a way to reach us (0065), and the export drawer copies the
/// log for an AI assistant (0094).
enum Clipboard {
    /// `lifetime` is for text that should not lie around, in seconds. It still
    /// reaches the person's other devices: pasting on a Mac is a good reason to
    /// copy. How long it stays there Apple does not say. A Mac's own clipboard
    /// has no such limit, so there it is ignored.
    static func copy(_ string: String, for lifetime: TimeInterval? = nil) {
        #if os(iOS)
        guard let lifetime else {
            UIPasteboard.general.string = string
            return
        }
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: string]],
                                      options: [.expirationDate: Date(timeIntervalSinceNow: lifetime)])
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }
}

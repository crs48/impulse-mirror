import Foundation
import os

/// The app's logging substrate (0051). One subsystem, one category per seam, so
/// `log stream --subsystem com.impulsemirror.mirror` and Console filter cleanly.
///
/// Privacy: `os.Logger` interpolations default to **private**, which is the
/// behaviour we want — forgetting an annotation redacts rather than leaks. Mark
/// `.public` only what is safe to read on a stranger's device: counts, error
/// codes, versions, enum cases. **Never** an app name, the user's own words, a
/// reflection, a journal transcript, or a URL — those are the product's entire
/// privacy surface.
///
///     Log.review.error("digest build failed: \(code, privacy: .public)")
///     Log.web.debug("ingested \(count, privacy: .public) captures for \(host)")
///                                                                    ↑ private
enum Log {
    private static let subsystem =
        Bundle.main.bundleIdentifier ?? "com.impulsemirror.mirror"

    static let interception = Logger(subsystem: subsystem, category: "interception")
    static let review       = Logger(subsystem: subsystem, category: "review")
    static let data         = Logger(subsystem: subsystem, category: "data")
    static let web          = Logger(subsystem: subsystem, category: "web")
    static let bridge       = Logger(subsystem: subsystem, category: "bridge")
    static let diagnostics  = Logger(subsystem: subsystem, category: "diagnostics")
}

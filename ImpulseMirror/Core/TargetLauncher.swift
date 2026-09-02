import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// One launcher, two kinds of claim (0061, extracted from
/// `QuickReflectionView` by 0078 so the connect guide's test shares it). A
/// custom scheme opens the ordinary way. An `https` entry is a **universal
/// link** (Grok ships no scheme at all — its IPA declares only an associated
/// domain), and those must open universal-links-only: a plain open of
/// `https://grok.com` with the app missing would bounce to the browser and
/// report *success*, which both strands the user on a website they did not
/// ask for and silences the failure path. With the option set, the OS opens
/// the URL only by handing it to the installed app that claims the domain;
/// otherwise the completion is `false`, same as a dead scheme.
///
/// What this deliberately does NOT do: touch `RetriggerGuard`. The intercept
/// stamps before launching so the automation's echo is swallowed; the
/// connect guide's test launches unstamped because the echo is the test.
/// Each caller makes that call itself.
@MainActor
enum TargetLauncher {
    /// Opens the target's app. Completion is `false` when the target has no
    /// scheme, the scheme has no handler, or no installed app claims the
    /// universal link.
    static func open(_ target: Target, completion: @escaping (Bool) -> Void) {
        // Resolve before launching (0088): a row created under an address the
        // catalog has since rekeyed still opens the live one, whether or not
        // the stored value has been healed yet.
        let address = SchemeRegistry.liveAddress(for: target.urlScheme)
        guard target.canDeepLink, let url = URL(string: address) else {
            completion(false)
            return
        }
        open(url, completion: completion)
    }

    static func open(_ url: URL, completion: @escaping (Bool) -> Void) {
        guard SchemeRegistry.isUniversalLink(url.absoluteString) else {
            #if canImport(UIKit)
            UIApplication.shared.open(url) { completion($0) }
            #else
            NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                DispatchQueue.main.async { completion(error == nil) }
            }
            #endif
            return
        }
        #if canImport(UIKit)
        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) {
            completion($0)
        }
        #else
        let config = NSWorkspace.OpenConfiguration()
        config.requiresUniversalLinks = true
        NSWorkspace.shared.open(url, configuration: config) { _, error in
            DispatchQueue.main.async { completion(error == nil) }
        }
        #endif
    }
}

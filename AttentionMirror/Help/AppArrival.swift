import Foundation

/// "You asked for this, it's here" (0065).
///
/// The confirmation a requester sees says *"we will let you know on the home
/// screen when this app is available"*. This is the half that makes that true,
/// and it is the reason there is no email field: closing the loop turns out to
/// need no address, no server call, and no personal data at all. The device
/// already knows what it asked for, and a later build already knows what
/// shipped. Comparing the two is the whole mechanism.
///
/// What it cannot do is reach somebody who requested an app and then deleted
/// Attention Mirror. That is the accepted loss, and the only thing an email
/// address would have bought.
enum AppArrival {
    /// Requested names that are now in the catalog, resolved to their entries.
    ///
    /// Reads the same latch `AppRequest` writes, and matches with the same
    /// comparison the request sheet used, so an app that answered "on our
    /// wishlist too" when asked for is recognised when it arrives.
    static func arrived(defaults: UserDefaults = .standard,
                        catalog: [SchemeRegistry.Entry] = SchemeRegistry.known)
        -> [(requested: String, entry: SchemeRegistry.Entry)] {
        AppRequest.sentNames(defaults).compactMap { name in
            AppNameMatch.entry(for: name, in: catalog).map { (name, $0) }
        }
    }

    /// The one to show, if any. One at a time: the notice is a row among the
    /// user's mirrors, and a stack of them would read as a list of chores
    /// rather than good news.
    static func next(defaults: UserDefaults = .standard,
                     catalog: [SchemeRegistry.Entry] = SchemeRegistry.known)
        -> (requested: String, entry: SchemeRegistry.Entry)? {
        arrived(defaults: defaults, catalog: catalog).first
    }

    /// Called once the user has seen it, whether or not they set the app up.
    /// Dropping the name is what stops the row reappearing forever; the app is
    /// in the catalog now, so the request has been answered either way.
    static func acknowledge(_ requested: String, defaults: UserDefaults = .standard) {
        AppRequest.forget(requested, defaults)
    }
}

import Foundation
import Observation
#if canImport(UserNotifications)
import UserNotifications
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Whether this device will actually deliver a push notification (0090), and
/// the one place that asks it to.
///
/// **Why a cache and not a live read.** `InterceptionGate.decide` is pure,
/// synchronous, and runs on three seams' actors;
/// `UNUserNotificationCenter.notificationSettings()` is async. Rather than
/// make the gate async — which would ripple through every seam and every
/// gate test — the status is read once and kept in `UserDefaults`, refreshed
/// on scene activation and after every ask. A stale value costs at most one
/// fire: a mirror set to Minimal on a device whose permission was revoked in
/// Settings posts one notification that never arrives, and the next
/// activation corrects it.
///
/// Deliberately device-local (0065's rule considered, and it passes without
/// argument): "has this phone allowed notifications" is a property of the
/// phone, not of the user's mirrors.
enum NotificationAccess {
    private static let store = UserDefaults.standard
    /// Pinned as a literal by `StoredValueTests`.
    static let allowedKey = "notifications.allowed"
    /// The once-ever latch on the full-alert prompt. Kept apart from
    /// `CloseReflectNotice.alertAskedKey` on purpose: that one belongs to
    /// 0087's parked prototype and this one ships.
    static let askedKey = "notifications.alertAsked"

    /// What the gate reads. `false` until something has confirmed otherwise,
    /// so a mirror set to Minimal on a device that has never been asked falls
    /// through to counting rather than posting into the void.
    static var allowed: Bool { store.bool(forKey: allowedKey) }

    /// Whether the once-ever prompt has been spent. A `.denied` device is
    /// past asking: `requestAuthorization` returns false without showing
    /// anything, which is the dead-end `StylePickerView` reads this to avoid.
    static var hasAsked: Bool { store.bool(forKey: askedKey) }

    #if canImport(UserNotifications)
    /// Re-read the system's answer. Called on scene activation, and after any
    /// request, so a permission turned off in iOS Settings reaches the gate.
    @discardableResult
    static func refresh(center: UNUserNotificationCenter = .current()) async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        // `.provisional` is deliberately NOT allowed here (0087's finding):
        // provisional delivery lands in Notification Center only, with no
        // banner, which for a question about the app you are opening right
        // now is the same as nothing. Minimal needs a real alert.
        let allowed = status == .authorized
        set(allowed)
        // What `hasAsked` promises, kept (0094): a device can be denied with
        // no ask of ours behind it, and offering it the prompt would be a
        // button that does nothing.
        if status == .denied, !hasAsked { store.set(true, forKey: askedKey) }
        return allowed
    }

    /// Ask for alert delivery, once ever, and report whether it is granted.
    ///
    /// KNOW THE STAKES (0087, unchanged): authorization is app-wide, so a
    /// decline sets `.denied` and revokes the provisional delivery the weekly
    /// review's announcements ride. There is no "degrade to quiet" on a
    /// decline; that is Apple's model, not ours. Hence at most one prompt per
    /// device, ever, and hence the picker says what it is about to ask before
    /// it asks.
    ///
    /// Returns the CURRENT answer in every branch, including the branches
    /// that show nothing: an already-denied device gets `false` immediately,
    /// which is what lets the picker skip the invisible request and go
    /// straight to its Settings note.
    static func requestAlertDelivery(center: UNUserNotificationCenter = .current()) async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized:
            set(true)
            return true
        case .notDetermined, .provisional:
            guard !hasAsked else { return await refresh(center: center) }
            let granted = (try? await center.requestAuthorization(options: [.alert])) ?? false
            // Latched AFTER the request resolves (0087 review pass 4): burning
            // it first meant a process death or a thrown request consumed the
            // once-ever ask with no prompt ever shown.
            store.set(true, forKey: askedKey)
            set(granted)
            return granted
        default:
            return await refresh(center: center)
        }
    }
    #endif

    static func set(_ allowed: Bool) {
        // Guarded on an actual change (0067's rule): this runs from scene
        // activation, and `@Observable` views watching a style row should not
        // re-render every time the app comes forward.
        if store.bool(forKey: allowedKey) != allowed {
            store.set(allowed, forKey: allowedKey)
        }
    }
}

/// The observable face of that answer, for SwiftUI (0090) — following the
/// repo's `PauseState` pattern, and for the identical reason.
///
/// `NotificationAccess` stays a plain UserDefaults enum because the gate reads
/// it synchronously from three seams outside any view. This is the one source
/// every permission-aware view watches, so turning notifications on in iOS
/// Settings and coming back updates the picker's note and the styles list's
/// marks without a hand-wired refresh hook on each of them.
///
/// It exists because the hand-wired version was wrong: the picker read the
/// value once in `.task`, and returning from Settings is a scene activation
/// rather than an appearance, so its warning outlived the thing it warned
/// about until the user navigated away and back (device, 2026-09-07).
@MainActor
@Observable
final class NotificationState {
    static let shared = NotificationState()

    private(set) var allowed: Bool = NotificationAccess.allowed
    /// True once iOS has spent its one prompt. From then on only iOS Settings
    /// can turn notifications on, and a button has to say so (0094).
    private(set) var asked: Bool = NotificationAccess.hasAsked

    private init() {}

    /// Ask the system and publish the answer. Called on every scene
    /// activation, which is what catches a permission changed while we were
    /// away.
    @discardableResult
    func refresh() async -> Bool {
        #if canImport(UserNotifications)
        let now = await NotificationAccess.refresh()
        #else
        let now = NotificationAccess.allowed
        #endif
        note(now)
        return now
    }

    /// Publish an answer we already have — the picker's request returns one,
    /// and re-asking the system for it would be a second round trip.
    ///
    /// Guarded on an actual change (0067's rule): a refresh runs on every
    /// activation, and an unconditional assignment re-renders every
    /// permission-aware view one frame after the app comes forward.
    func note(_ granted: Bool) {
        if allowed != granted { allowed = granted }
        if asked != NotificationAccess.hasAsked { asked = NotificationAccess.hasAsked }
    }

    #if os(iOS)
    /// Turn notifications on, by whichever road is left (0094): the system's
    /// one prompt, or iOS Settings once that has been spent.
    func turnOn() {
        guard asked else {
            Task { note(await NotificationAccess.requestAlertDelivery()) }
            return
        }
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
    #endif
}

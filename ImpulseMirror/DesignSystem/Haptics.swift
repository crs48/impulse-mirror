#if os(iOS)
import UIKit
#endif

/// Taptic feedback, in one place (0068).
///
/// Tap-to-speak spreads three beats across the second or so it takes to open a
/// microphone — the tap landing, the microphone going live, the stop —
/// during which the user is looking at the mic and not at the screen. The
/// haptics carry state the eyes are not collecting. Rather than scatter
/// `#if os(iOS)` through the view, every call goes through here and the Mac
/// gets silence.
///
/// The generators are **kept**, not created per call. `prepare()` warms the
/// taptic engine on the instance it is called on, so a fresh generator per beat
/// would throw that warm-up away and land the tick late enough to feel like a
/// different event. That matters most for the middle beat, which fires a full
/// second after the tap that prepared it.
@MainActor
enum Haptics {

    enum Impact { case rigid, soft, light }

    #if os(iOS)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let notifier = UINotificationFeedbackGenerator()
    #endif

    /// Call while the screen is appearing: every beat the flow can fire is
    /// warmed here, while there is still time for the engine to spin up.
    static func prepare() {
        #if os(iOS)
        rigid.prepare()
        soft.prepare()
        light.prepare()
        #endif
    }

    static func impact(_ style: Impact) {
        #if os(iOS)
        switch style {
        case .rigid: rigid.impactOccurred()
        case .soft:  soft.impactOccurred()
        case .light: light.impactOccurred()
        }
        #endif
    }

    static func success() {
        #if os(iOS)
        notifier.notificationOccurred(.success)
        #endif
    }
}

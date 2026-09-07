import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

#if canImport(UIKit)
/// Asks for the keyboard once, invisibly, before the user needs it (0088).
///
/// Distinct problem from `CatalogPrewarm`, and a distinct mechanism.
/// `CatalogPrewarm` warms SwiftUI's one-time view-type-metadata cost in a
/// throwaway window that deliberately never joins a real window scene — that
/// is what keeps it invisible. This is warming something else: iOS pays a
/// documented, OS-level cost the first time any app in a process asks for
/// the keyboard (Apple's own developer forums describe it as the system
/// "caching various properties of the keyboard" on first activation,
/// independent of the app's code — see
/// https://developer.apple.com/forums/thread/721198). `.searchable` is
/// backed by a real keyboard, and nothing else in this app asks for text
/// input before someone taps into search, so that one-time cost otherwise
/// lands on the first real search — which is the specific symptom reported
/// against this screen: fast on every reopen, slow only the first time in a
/// session.
///
/// A hidden window works for `CatalogPrewarm` precisely because it stays
/// outside the app's real scene; a text field there is a plausible
/// candidate to be *ignored* by the same real-window-only machinery this is
/// trying to warm. So this has to live inside the app's actual window —
/// zero-sized, hidden, briefly first responder, then not.
///
/// **Unverified on device.** The mechanism above is real and documented, but
/// nothing in this codebase's test harness can observe iOS's own keyboard
/// warm-up — that lives in a system process a headless XCTest run never
/// touches. This needs a device check of the thing it claims to fix (a cold
/// launch, then straight into search) before it can be called confirmed
/// rather than plausible.
struct KeyboardPrewarm: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextField {
        let field = UITextField(frame: .zero)
        field.isHidden = true
        field.isUserInteractionEnabled = false
        // Off the current runloop turn: the field needs to actually be in
        // the window hierarchy (this method's return value assigned to a
        // superview) before `becomeFirstResponder()` can do anything.
        DispatchQueue.main.async {
            field.becomeFirstResponder()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                field.resignFirstResponder()
            }
        }
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {}
}
#endif

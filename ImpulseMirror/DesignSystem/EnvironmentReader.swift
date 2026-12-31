import SwiftUI

/// Reads one value of the environment, so that the screen around it need not
/// (0094).
///
/// **A screen that pushes a page with `navigationDestination(item:)` or
/// `(isPresented:)` must not read `dismiss` or `openURL` itself.** iOS 17 makes
/// both anew each time the navigation stack updates. A screen that reads one is
/// drawn again for it, drawing it registers its page again, and that updates
/// the stack. The app froze on the tap that opened the page: a mirror's setup
/// guide and its entries, until this existed. iOS 26 does not do it, so nothing
/// but `testNoScreenThatPushesAPageReadsWhatChangesWithIt` would notice.
struct EnvironmentReader<Value, Content: View>: View {
    @Environment private var value: Value
    private let content: (Value) -> Content

    init(_ key: KeyPath<EnvironmentValues, Value>,
         @ViewBuilder content: @escaping (Value) -> Content) {
        _value = Environment(key)
        self.content = content
    }

    var body: some View { content(value) }
}

extension View {
    /// Closes the screen this stands on, once `isDone`. For the screens above:
    /// they can set a flag of their own and leave `dismiss` alone.
    func dismissed(when isDone: Bool) -> some View {
        background {
            EnvironmentReader(\.dismiss) { dismiss in
                Color.clear.onChange(of: isDone) { if isDone { dismiss() } }
            }
        }
    }
}

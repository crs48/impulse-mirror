import SwiftUI

/// The home's one explanation of an app that opened with no question (0094).
///
/// Shown once per device, the first time the cooldown has actually held the
/// reflection screen back: before that there is nothing to explain, and a
/// mirror that goes quiet without a word reads as one that broke. Plain data
/// and closures, like the rest of `HomeScroll`, so its goldens can build it.
struct CooldownCard: View {
    let app: String
    let length: ScreenCooldown.Length
    /// Do opens in between already send a push notification?
    let notifies: Bool
    /// Has iOS spent its one prompt? See `NotificationState.asked`.
    var asked = false
    var onNotify: () -> Void = {}
    var onChange: () -> Void = {}
    var onDismiss: () -> Void = {}

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text(CooldownPhrase.cardTitle(app: app))
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, Tokens.Space.l)   // clear of the ✕
                Text(words)
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                // Side by side where they fit, stacked at large text.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Tokens.Space.s) { actions }
                    VStack(alignment: .leading, spacing: Tokens.Space.s) { actions }
                }
                .padding(.top, Tokens.Space.xs)
            }
            .padding(Tokens.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) { close }
        }
    }

    private var words: String {
        let rule = CooldownPhrase.cardBody(app: app, length: length, notifies: notifies)
        #if os(iOS)
        if !notifies, asked { return "\(rule) \(CooldownPhrase.cardSettings)" }
        #endif
        return rule
    }

    @ViewBuilder private var actions: some View {
        // The Mac posts no notifications (0090), so it has none to offer.
        #if os(iOS)
        if !notifies {
            action(CooldownPhrase.cardNotify(asked: asked), onNotify)
        }
        #endif
        action(CooldownPhrase.cardChange, onChange)
    }

    private func action(_ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title)
                .font(.amLabel)
                .foregroundStyle(Tokens.textPrimary)
                .padding(.horizontal, Tokens.Space.m)
                .padding(.vertical, Tokens.Space.xs)
                .frame(minHeight: Tokens.secondaryHeight)
                .fixedSize(horizontal: false, vertical: true)   // outside the frame, as in `SandNote`
                .overlay(Capsule().strokeBorder(Tokens.outline, lineWidth: Tokens.outlineWidth))
                .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
    }

    private var close: some View {
        Button(action: onDismiss) {
            Image(systemName: "xmark")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textSecondary)
                .frame(width: Tokens.secondaryHeight, height: Tokens.secondaryHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .padding(.top, Tokens.Space.xs)   // level with the title's first line
        .accessibilityLabel("Close")
    }
}

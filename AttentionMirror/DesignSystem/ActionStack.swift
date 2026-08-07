import SwiftUI

/// The bottom action block (0060). Secondary actions sit ABOVE the primary,
/// so the primary capsule lands on identical pixels on every screen that
/// uses this. That invariant used to be a comment about magic numbers in
/// QuickReflectionView; now it is a property of the component.
struct ActionStack<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: Tokens.Space.m) { content() }
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, 10)
    }
}

/// The solid ink capsule. One per screen, always the ActionStack's bottom slot.
struct PrimaryAction: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.amAction)
                .foregroundStyle(Tokens.onInk)
                .frame(maxWidth: .infinity)
                .frame(height: Tokens.primaryHeight)
                .background(Capsule().fill(Tokens.textPrimary))
        }
        .buttonStyle(.pressable)   // 0066 — .plain shipped no pressed state
    }
}

/// The muted ghost. `height` exists for the one case where a ghost occupies
/// the primary slot (the intercept's "Skip & Open", which morphs into the
/// primary in place) and must keep that slot's geometry.
struct SecondaryAction: View {
    let title: String
    var height: CGFloat = Tokens.secondaryHeight
    let action: () -> Void

    init(_ title: String, height: CGFloat = Tokens.secondaryHeight,
         action: @escaping () -> Void) {
        self.title = title
        self.height = height
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
        .buttonStyle(.pressable)
    }
}

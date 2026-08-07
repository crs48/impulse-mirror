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

/// The solid ink capsule. One per screen — the ActionStack's bottom slot on the
/// screens that have one, and inline on a report screen that doesn't (0067: the
/// mirror's "Write a reflection", which is the only capsule on that page).
///
/// `systemImage` is optional and off by default: the action screens name their
/// action in words alone, and an icon there would be decoration. It exists for
/// the mirror's button, which took over the compose glyph the toolbar gave up.
///
/// **Titles are Title Case** (0067, Ananta), extending 27db71b's navigation-title
/// rule to this button: "Save Reflection", "Write a Reflection", "Continue to
/// Reddit". Short articles and prepositions stay lowercase, as they do in the
/// navigation titles. `SecondaryAction` is deliberately NOT included — the ghost
/// is a quieter thing and reads as a sentence ("Put it down").
struct PrimaryAction: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage {
                    Label(title, systemImage: systemImage)
                } else {
                    Text(title)
                }
            }
            .font(.amAction)
            .foregroundStyle(Tokens.onInk)
            .frame(maxWidth: .infinity)
            .frame(height: Tokens.primaryHeight)
            .background(Capsule().fill(Tokens.textPrimary))
        }
        .buttonStyle(.pressable)   // 0068 — .plain shipped no pressed state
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

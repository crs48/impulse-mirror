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

extension View {
    /// The ground under a block of buttons that a page scrolls beneath (0094): a
    /// short fade into solid paper, the setup guide's look. At the larger text
    /// sizes the last line showing would otherwise run straight into the first
    /// button, in the same ink.
    func actionGround() -> some View {
        padding(.top, Tokens.Space.l)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [Tokens.surface.opacity(0), Tokens.surface],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: Tokens.Space.l)
                    Tokens.surface
                }
                .ignoresSafeArea()
            }
    }
}

/// The solid ink capsule. One per screen — the ActionStack's bottom slot on the
/// screens that have one, and inline on a report screen that doesn't (0067: the
/// mirror's "Write a reflection", which is the only capsule on that page unless
/// the person named the mirror themself: then the reach has one too, 0094).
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
            PrimaryActionLabel(title, systemImage: systemImage)
        }
        .buttonStyle(.plain)
    }
}

/// `PrimaryAction`'s face without the button, for the one verb that cannot be
/// one: a `ShareLink` brings its own (0094).
struct PrimaryActionLabel: View {
    let title: String
    var systemImage: String?

    init(_ title: String, systemImage: String? = nil) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Group {
            if let systemImage {
                // The glyph does not shrink with the title, so where the two do
                // not fit side by side the title goes alone (0094).
                ViewThatFits {
                    Label(title, systemImage: systemImage)
                    Text(title)
                }
            } else {
                Text(title)
            }
        }
        .font(.amAction)
        .fitsItsButton()
        .foregroundStyle(Tokens.onInk)
        .frame(maxWidth: .infinity)
        .frame(height: Tokens.primaryHeight)
        .background(Capsule().fill(Tokens.textPrimary))
    }
}

/// The destructive ghost (0076). `SecondaryAction`'s geometry in the system's
/// destructive red rather than a palette token: `Tokens` is a closed paper/ink
/// system with no red in it, and a one-caller red token would drift from the
/// system dialogs this button opens.
///
/// Title Case, like `PrimaryAction` and unlike `SecondaryAction`: this names an
/// act, it is not a sentence the user says to themselves.
struct DestructiveAction: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            Text(title)
                .font(.amBody)
                .fitsItsButton()
                .foregroundStyle(Color.red)
                .frame(maxWidth: .infinity)
                .frame(height: Tokens.secondaryHeight)
        }
        .buttonStyle(.plain)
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
                .fitsItsButton()
                .foregroundStyle(Tokens.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    func fitsItsButton() -> some View { modifier(ButtonTitleFit()) }
}

/// What a button's title does at the accessibility text sizes (0094). The button
/// cannot grow with it: other screens are laid out on its height
/// (`Tokens.primaryHeight`). So the title shrinks until all of it shows, where it
/// used to be cut off: "I'm Reaching f…".
private struct ButtonTitleFit: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let shrinks = typeSize.isAccessibilitySize
        content
            .lineLimit(shrinks ? 1 : nil)
            .minimumScaleFactor(shrinks ? 0.5 : 1)
            .padding(.horizontal, shrinks ? Tokens.Space.m : 0)
    }
}

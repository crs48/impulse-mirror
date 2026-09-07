import SwiftUI

/// The terminal row of the home's "Your mirrors" card (0088): the way to a
/// second mirror, sitting in the group it extends.
///
/// It exists because the way in went missing. 0060 left the home deliberately
/// without a `+` — "adding an app is a rare setup act, not a top-level action"
/// — and leaned on the empty state to carry the invitation. 0072 then gave the
/// app onboarding with no Skip and a picker that creates a `Target` mid-flow,
/// so every user now arrives on the home with a mirror already made and the
/// empty state is reachable only by removing every one you have. Onboarding's
/// closing promise ("you can add more anytime") was being answered nowhere on
/// the screen that follows it.
///
/// **Still not in the toolbar**, and that principle is intact. The home bar
/// holds acts on the whole screen (the pause) or the whole app (settings);
/// this acts on one list, and it is drawn inside that list. 0067 already
/// removed a control from beside the "Your mirrors" label for reading as a
/// label rather than a control, and 0086 removed the bottom bar for carrying
/// one rare action.
///
/// **Not an `AppRow` case.** Every AppRow leads with a letter avatar derived
/// from an app's name, and this row names no app; threading "or a symbol"
/// through it would complicate every existing caller for one row. It borrows
/// the geometry instead — the 44pt chip, `Tokens.rowHeight`, the same
/// horizontal padding — so the divider above it lands exactly where every
/// other divider in the card does.
///
/// Three signals say "not a mirror", because the objection to a row like this
/// is that it reads as a fourth app: the plus glyph where a letter would be,
/// **no chevron** (a chevron means push in this app and this presents the
/// catalog as a sheet), and secondary ink so the row reads after the mirrors
/// rather than alongside them.
///
/// **The home goldens make this row look wrong; it is not.** They render
/// `HomeScroll.content` through `ImageRenderer` with no NavigationStack
/// around it, and a `NavigationLink` label drawn that way comes out at about
/// half strength — measured at (245,243,236) where `Tokens.chip` is
/// (236,229,216). This row is a plain `Button`, so it renders at full
/// strength and its chip reads darker than the letter avatars above it in
/// the PNG. On device, inside the real stack, all four chips are the same
/// sand. Do not dim this row to match a golden: that is designing to a
/// rendering artifact, and it would make the row too faint in the app.
///
/// The word is **"Add"**, not "Create" (0088). Onboarding's own screen is
/// titled "Create Your First Mirror" and its subtitle says "you can add more
/// anytime": create is the hero moment, once, and add is every one after. This
/// row is the second case and answers that sentence in its own words. It is
/// also the honest verb — the tap opens a 220-app catalog and creates nothing;
/// `MirrorCreation.track` runs later, when an app is picked.
struct AddMirrorRow: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.m) {
                Image(systemName: "plus")
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.onChip)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Tokens.chip)
                    )
                Text("Add a mirror")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                Spacer(minLength: Tokens.Space.s)
            }
            .padding(.horizontal, Tokens.Space.m)
            .frame(minHeight: Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a mirror")
        .accessibilityHint("Choose an app to reflect on before opening")
    }
}

#Preview {
    VStack(spacing: Tokens.Space.l) {
        Card {
            AppRow(name: "Instagram", detail: "14 today")
            CardDivider(inset: Tokens.rowDividerInset)
            AddMirrorRow {}
        }
    }
    .padding(Tokens.gutter)
    .background(Tokens.surface)
}

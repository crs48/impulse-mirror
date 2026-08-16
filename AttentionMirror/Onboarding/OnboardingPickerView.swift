import SwiftUI
import SwiftData

/// "Create Your First Mirror" (0072) — the shortlist, not the catalog.
///
/// The 220-app catalog with its search field and A-Z rail is the right screen
/// for *managing* mirrors and the wrong one for making a first choice: a
/// first-run user has no opinion to search with, and a wall of options at the
/// moment of highest intent is where they stall. Five apps, one tap, and
/// "you can add more anytime" — which is true, and is where the catalog lives.
///
/// The five are read out of `SchemeRegistry`, never hardcoded, so a rename or
/// a scheme fix in the catalog reaches this screen too. Creation goes through
/// `MirrorCreation`, so `firstTargetAdded` still has exactly one emitter.
struct OnboardingPickerView: View {
    @Environment(\.modelContext) private var ctx
    var onContinue: (Target) -> Void

    @State private var selected: String?

    /// The shortlist, in the mockups' order. Deliberately the apps people
    /// actually reach for without meaning to — the ones this product is for.
    private static let names = ["Reddit", "Instagram", "TikTok", "YouTube", "X"]

    private var entries: [SchemeRegistry.Entry] {
        Self.names.compactMap { name in
            SchemeRegistry.known.first { $0.name == name }
        }
    }

    var body: some View {
        // A ScrollView on the app's gutter, exactly like the home screen: this
        // is a content screen, not a hero one, and it was reading as a
        // different app's screen on a wider margin with nothing above the
        // title (Ananta, 2026-08-13).
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Create Your First Mirror")
                    .font(.amHeadline)
                    .foregroundStyle(Tokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Pick one app to start. You can add more anytime.")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Tokens.Space.s)

                Card {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        Button {
                            selected = entry.name
                        } label: {
                            AppRow(name: entry.name,
                                   accessory: selected == entry.name ? .checkmark : .none)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == entry.name ? [.isSelected] : [])
                        if index < entries.count - 1 {
                            CardDivider(inset: Tokens.rowDividerInset)
                        }
                    }
                }
                .padding(.top, Tokens.Space.l)
                .motion(Motion.response, value: selected)
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, OnboardingLayout.topInset)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                PrimaryAction("Continue") {
                    guard let entry = entries.first(where: { $0.name == selected }) else { return }
                    onContinue(MirrorCreation.track(entry, in: ctx))
                }
                // Present but disabled, rather than hidden: the capsule is the
                // page's anchor, and a button that appeared once you chose
                // would move the one thing the eye is resting on.
                //
                // `.disabled`, not `.allowsHitTesting(false)` — that only stops
                // touches. VoiceOver still announced an enabled "Continue",
                // and activating it did nothing and said nothing. This marks it
                // not-enabled, so it is read as dimmed.
                .opacity(selected == nil ? 0.35 : 1)
                .disabled(selected == nil)
                .motion(Motion.response, value: selected == nil)
            }
        }
    }
}

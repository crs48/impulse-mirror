import SwiftUI
import SwiftData

/// "Create Your First Mirror" (0072) — the shortlist, not the catalog.
///
/// The full catalog, with its search field and A-Z rail, is the right screen
/// for *managing* mirrors and the wrong one for making a first choice: a
/// first-run user has no opinion to search with, and a wall of options at the
/// moment of highest intent is where they stall. Five apps, one tap, and
/// "you can add more anytime" — which is true, and is where the catalog lives.
///
/// The five are read out of `SchemeRegistry`, never hardcoded, so a rename or
/// a scheme fix in the catalog reaches this screen too. Creation goes through
/// `MirrorCreation`, so `firstTargetAdded` still has exactly one emitter.
///
/// **0088** — the shortlist is not the only door any more. "Or pick from all
/// N supported apps" opens `OnboardingAppBrowser`, a search-and-browse sheet
/// over the whole catalog for the person who already knows their app and it
/// is not one of the five. Picking there calls `onContinue` the same way the
/// shortlist's own "Continue" does, so `OnboardingHost`'s step machinery
/// never learns the difference.
struct OnboardingPickerView: View {
    @Environment(\.modelContext) private var ctx
    var onContinue: (Target) -> Void

    @State private var selected: String?
    /// 0088 — the way to the other ~140 apps. Presents `OnboardingAppBrowser`;
    /// a pick there calls `onContinue` directly (below, in the sheet), the
    /// same call the shortlist's own "Continue" button makes, so a first
    /// mirror made this way is indistinguishable from one made off the
    /// shortlist. Deliberately not the shortlist's own select-then-Continue
    /// two-step: searching the catalog and tapping a result already is the
    /// deliberate choice that confirmation exists to guard against a bare
    /// tap on the five-row grid.
    @State private var showingBrowser = false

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
                OnboardingScreenHeader(
                    title: "Create Your First Mirror",
                    subtitle: "Pick one app to start. You can add more anytime.")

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
                .padding(.top, OnboardingScreenHeader.toContent)
                .motion(Motion.response, value: selected)

                // 0088 — the shortlist is five apps on purpose (a first-run
                // user has no opinion to search with); this is the escape for
                // the person who already knows exactly which app they want
                // and it isn't one of the five. Quiet on purpose: secondary
                // ink, no card, centered under the real choice rather than
                // beside it, so it reads as an alternative and not a second
                // primary action.
                Button {
                    showingBrowser = true
                } label: {
                    Text("Or pick from all \(SchemeRegistry.known.count) supported apps")
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .padding(.top, Tokens.Space.l)
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, OnboardingLayout.topInset)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.surface.ignoresSafeArea())
        // 0088 — a pick here calls `onContinue` directly, the same call
        // "Continue" below makes for the shortlist: onboarding's own step
        // machinery (`OnboardingHost.advance`) cannot tell a browsed choice
        // from a shortlist one. No second confirmation — searching 145 apps
        // and tapping one already is the deliberate choice "Continue" exists
        // to confirm for the five-row grid, where a tap alone could be a
        // change of mind mid-scan.
        .sheet(isPresented: $showingBrowser) {
            OnboardingAppBrowser { entry in
                onContinue(MirrorCreation.track(entry, in: ctx))
            }
        }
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

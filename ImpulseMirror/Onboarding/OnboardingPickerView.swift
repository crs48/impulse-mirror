import SwiftUI

/// Step 1 — "Pick One App to Mirror" (0082 screen 1a).
///
/// The featured shortlist over the full catalog: a first-run user has no
/// opinion to search with, and a wall of options at the moment of highest
/// intent is where they stall. The shortlist is the overlays that declare
/// `featured: true` — curation is pack data, not code (0082 finding 6) — in
/// the design's order, and "See all N supported apps" opens the catalog
/// sheet (1b) for everyone else.
///
/// **Nothing is persisted here.** The old picker minted the `Target` on
/// Continue; the funnel defers that to purchase (0082: the store holds
/// nothing until money changes hands, which is also what makes the demo's
/// zero-rows rule checkable). The choice travels as pack data — an entry
/// name and a pack id in `OnboardingProgress`.
struct OnboardingPickerView: View {
    var onContinue: (StudyCatalog.Choice) -> Void

    /// Built once per presentation (~15 small JSON reads). `@State` with an
    /// initial value, not a computed property: the catalog must not be
    /// re-read from disk on every body pass.
    @State private var catalog = StudyCatalog.load()
    @State private var selected: StudyCatalog.App?
    @State private var showingCatalog = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                FunnelEyebrow(text: FunnelCopy.step(1))
                    .padding(.bottom, Tokens.Space.s)
                OnboardingScreenHeader(title: FunnelCopy.pickTitle,
                                       subtitle: FunnelCopy.pickSubtitle)

                Card {
                    ForEach(Array(catalog.featured.enumerated()), id: \.element.id) { index, app in
                        Button {
                            selected = app
                        } label: {
                            AppRow(name: app.name,
                                   accessory: selected?.id == app.id ? .checkmark : .none)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected?.id == app.id ? [.isSelected] : [])
                        if index < catalog.featured.count - 1 {
                            CardDivider(inset: Tokens.rowDividerInset)
                        }
                    }
                }
                .padding(.top, OnboardingScreenHeader.toContent)
                .motion(Motion.response, value: selected?.id)

                // The door to the full list (1b): confirming we support their
                // app is step 1's real job — a user whose app is missing must
                // leave here, not after paying.
                Button {
                    showingCatalog = true
                } label: {
                    HStack {
                        Text(FunnelCopy.seeAll(catalog.count))
                            .font(.amBody.weight(.semibold))
                            .foregroundStyle(Tokens.textPrimary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.amCaption.weight(.semibold))
                            .foregroundStyle(Tokens.textTertiary)
                    }
                    .padding(.horizontal, Tokens.Space.m + 2)
                    .frame(height: Tokens.rowHeight)
                    .background(
                        RoundedRectangle(cornerRadius: Tokens.bannerRadius,
                                         style: .continuous)
                            .fill(Tokens.surfaceRaised.opacity(0.6))
                    )
                }
                .buttonStyle(.pressable)
                .padding(.top, Tokens.Space.m)
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, OnboardingLayout.topInset)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                PrimaryAction(selected.map { FunnelCopy.mirrorCTA($0.name) }
                              ?? FunnelCopy.mirrorCTA("One App")) {
                    confirm()
                }
                // Present but disabled, rather than hidden: the capsule is the
                // page's anchor, and a button that appeared once you chose
                // would move the one thing the eye is resting on.
                .opacity(selected == nil ? 0.35 : 1)
                .disabled(selected == nil)
                .motion(Motion.response, value: selected == nil)
            }
        }
        .sheet(isPresented: $showingCatalog) {
            OnboardingCatalogSheet(catalog: catalog, selected: $selected) {
                showingCatalog = false
                confirm()
            }
        }
        // Preselect the first featured app so the CTA opens already naming a
        // choice — the design's own resting state (1a shows Instagram
        // checked). One-time; a user's tap wins from then on.
        .onAppear {
            if selected == nil { selected = catalog.featured.first }
        }
    }

    private func confirm() {
        guard let selected, let choice = catalog.choice(for: selected) else {
            // The pack files could not resolve — an authoring failure the
            // validator should have caught. Nothing to do here but log; the
            // CTA stays and a retry re-reads the library.
            Log.interception.error("funnel: pack resolution failed for \(selected?.packId ?? "nil", privacy: .public)")
            return
        }
        onContinue(choice)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Step 1 · picker") {
    OnboardingPickerView { _ in }
}
#endif

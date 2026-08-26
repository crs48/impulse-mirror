import SwiftUI

/// Step 2 — the demo mirror (0082 screens 1c–1e): the real intercept surface
/// in demo mode, the Saved screen, and the count screen. The demo is the
/// product teaching itself — it replaced 0072's carousel pages as the concept
/// teaching, which is why it uses `ReflectionContainer`'s demo mode and not a
/// lookalike.
///
/// **The phase is view state, deliberately.** A demo answer is memory-only
/// (the quarantine, 0082 finding 5), so there is nothing honest to resume
/// into: killed anywhere in here, the funnel resumes at the demo's first
/// screen. The step itself is the persisted resume point
/// (`OnboardingProgress.step == .demo`), the sub-screen is not.
struct OnboardingDemoStep: View {
    let choice: StudyCatalog.Choice
    /// Leaves for step 3 — from "Skip demo", or the count screen's CTA.
    var onContinue: () -> Void

    private enum Phase: Equatable {
        case mirror
        case saved(String)
        case count
    }

    @State private var phase: Phase = .mirror
    /// The transient target the demo surface renders — created here, held
    /// here, inserted NOWHERE. It dies with this screen; the zero-rows test
    /// pins that the store never sees it.
    @State private var transientTarget: Target

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(choice: StudyCatalog.Choice, onContinue: @escaping () -> Void) {
        self.choice = choice
        self.onContinue = onContinue
        _transientTarget = State(initialValue: Target(
            displayName: choice.appName,
            urlScheme: choice.app.entry.scheme,
            sfSymbol: choice.app.entry.symbol))
    }

    /// The demo's screens slide like the host's steps — they are steps, just
    /// unpersisted ones.
    private static let step = AnyTransition.asymmetric(
        insertion: .move(edge: .trailing),
        removal: .move(edge: .leading))

    var body: some View {
        ZStack {
            switch phase {
            case .mirror:
                DemoReflectionView(target: transientTarget, demo: ReflectionDemo(
                    prompt: choice.pack.prompt,
                    stickerNote: FunnelCopy.demoSticker(choice.appName),
                    onSave: { text, _ in
                        withAnimation(reduceMotion ? nil : Motion.transition) {
                            // Nothing said → nothing was saved, so claiming
                            // "Saved" would be a lie; the count screen makes
                            // the aggregate pitch either way.
                            phase = text.map(Phase.saved) ?? .count
                        }
                    },
                    onSkip: onContinue))
                .transition(Self.step)
            case .saved(let text):
                DemoSavedView(appName: choice.appName, text: text) {
                    withAnimation(reduceMotion ? nil : Motion.transition) {
                        phase = .count
                    }
                }
                .transition(Self.step)
            case .count:
                DemoCountView(appName: choice.appName, onContinue: onContinue)
                    .transition(Self.step)
            }
        }
    }
}

/// 1d — "Saved. That's the whole ritual." The words the user just gave,
/// rendered as the first journal-entry card they ever see — from memory,
/// never from a row (there is no row).
struct DemoSavedView: View {
    let appName: String
    let text: String
    var onNext: () -> Void

    /// The card's timestamp: now, formatted like the journal's. Captured once
    /// so the card does not tick.
    @State private var time = Date.now.formatted(date: .omitted, time: .shortened)

    var body: some View {
        VStack(spacing: 0) {
            DemoSticker(note: nil)
                .padding(.top, Tokens.Space.m)

            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .fill(Tokens.chip)
                    .frame(width: 74, height: 74)
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Tokens.onChip)
            }
            .accessibilityHidden(true)

            Text(FunnelCopy.savedTitle)
                .font(.amHeadline)
                .foregroundStyle(Tokens.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.l)

            Card {
                VStack(alignment: .leading, spacing: Tokens.Space.xs + 2) {
                    Text(FunnelCopy.savedCardCaption(appName, time: time))
                        .font(.amCaption.weight(.semibold))
                        .foregroundStyle(Tokens.textTertiary)
                    Text("\u{201C}\(text)\u{201D}")
                        .font(.amBody)
                        .foregroundStyle(Tokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Tokens.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, Tokens.Space.l)

            Text(FunnelCopy.savedNote)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.m)
                .padding(.horizontal, Tokens.Space.l)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Tokens.gutter)
        .frame(maxWidth: .infinity)
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                PrimaryAction(FunnelCopy.savedNext, action: onNext)
            }
        }
    }
}

/// 1e — the count screen: the aggregate pitch in one screen, over the
/// narrative day `DemoSeed` owns (so the funnel, the fixtures, and the lab
/// previews tell one story). The ghost "Open {app}" is a *drawn disabled
/// affordance* — it teaches where the flow would go, and it does nothing,
/// which is the honesty pattern the design names.
struct DemoCountView: View {
    let appName: String
    var onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DemoSticker(note: nil)
                .frame(maxWidth: .infinity)
                .padding(.top, Tokens.Space.m)

            Text(FunnelCopy.countHeadline(appName,
                                          times: DemoSeed.demoDay.count))
                .font(.amHeadline)
                .foregroundStyle(Tokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.xl)

            HStack(spacing: Tokens.Space.s) {
                ForEach(DemoSeed.demoDay, id: \.time) { moment in
                    momentCard(moment)
                }
            }
            .padding(.top, Tokens.Space.l)

            Text(FunnelCopy.countNote)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.m)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Tokens.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                ghostOpen
                PrimaryAction(FunnelCopy.continueSetup, action: onContinue)
            }
        }
    }

    private func momentCard(_ moment: DemoSeed.DemoMoment) -> some View {
        VStack(spacing: 2) {
            Text(moment.time)
                .font(.amCaption.weight(.bold))
                .foregroundStyle(moment.pending ? Tokens.textTertiary
                                                : Tokens.textPrimary)
            Text(moment.caption)
                .font(.amCaption)
                .foregroundStyle(moment.pending ? Tokens.textTertiary
                                                : Tokens.textSecondary)
        }
        .padding(.vertical, Tokens.Space.m)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: Tokens.bannerRadius, style: .continuous)
                .fill(moment.pending ? Tokens.surfaceRaised.opacity(0.5)
                                     : Tokens.surfaceRaised)
                .shadow(color: Tokens.cardShadow.opacity(moment.pending ? 0 : 1),
                        radius: 3, y: 1)
        )
        .accessibilityElement(children: .combine)
    }

    /// Not a `Button` on purpose: it is drawn, not offered. VoiceOver reads
    /// the whole sentence as static text so nobody hunts for a control that
    /// is not one.
    private var ghostOpen: some View {
        HStack(spacing: Tokens.Space.s) {
            Text(FunnelCopy.ghostOpen(appName))
                .font(.amAction)
            Text(FunnelCopy.ghostAside)
                .font(.amCaption)
        }
        .foregroundStyle(Tokens.textTertiary)
        .frame(maxWidth: .infinity)
        .frame(height: Tokens.primaryHeight)
        .background(Capsule().strokeBorder(Tokens.outline.opacity(0.6),
                                           lineWidth: Tokens.outlineWidth))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Step 2 · demo mirror") {
    OnboardingDemoStep(choice: .previewInstagram()) {}
}

#Preview("Step 2 · saved") {
    DemoSavedView(appName: "Instagram",
                  text: "bored on the couch, wondering what everyone's up to") {}
}

#Preview("Step 2 · the count") {
    DemoCountView(appName: "Instagram") {}
}
#endif

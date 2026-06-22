import SwiftUI
import SwiftData

/// The two-zone reflection screen (0005):
/// - TOP (content layer, opaque): one glanceable trend about this target.
/// - BOTTOM (control layer, glass/material, thumb zone): reason buttons + the
///   always-reachable Open / Never mind actions.
///
/// Non-blocking (0001): Open and Never mind are always one tap away; picking a
/// reason is optional. Both outcomes are logged — "never mind" is first-class.
struct ReflectionView: View {
    let target: Target
    let startedAt: Date
    var surface: String = "appIntent"
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Query(sort: \Reason.sortOrder) private var reasons: [Reason]

    @State private var addingReason = false
    @State private var newReasonText = ""
    @FocusState private var addFocused: Bool
    @State private var showingSitWith = false
    @State private var showingJournal = false

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        VStack(spacing: 0) {
            contentLayer
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding()
                .background(Color(.systemBackground))

            controlLayer
                .padding()
                .background(Color(.systemBackground))
        }
    }

    // MARK: TOP — just the app being opened

    private var contentLayer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(target.displayName, systemImage: target.sfSymbol)
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
            Spacer(minLength: 0)
            // Voice journaling, front and center (0005/0012) — Pro feature.
            if Entitlements.shared.canAuthor {
                micButton.frame(maxWidth: .infinity, alignment: .center)
            }
            Spacer(minLength: 0)
        }
    }

    private var micButton: some View {
        Button { showingJournal = true } label: {
            VStack(spacing: 10) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(Circle().fill(Color.accentColor))
                Text("Say more")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: BOTTOM — controls in the thumb zone

    private var controlLayer: some View {
        VStack(spacing: 14) {
            Theme.prompt("Why are you opening this?")

            LazyVGrid(columns: columns, spacing: 10) {
                // Fast path stays capped (0003 choice-overload caution).
                ForEach(Array(reasons.prefix(6))) { reason in
                    Button { proceed(reason: reason) } label: {
                        GlassControl(shape: RoundedRectangle(cornerRadius: Theme.corner)) {
                            Text(reason.label)
                                .font(.system(.callout, design: .rounded).weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: false)
                }

                // Inline quick-add (0003, Pro): type → canonical-tagged → saved → selected.
                if Entitlements.shared.canAuthor && !addingReason {
                    Button { addingReason = true; addFocused = true } label: {
                        RoundedRectangle(cornerRadius: Theme.corner)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                            .foregroundStyle(.secondary)
                            .overlay {
                                Label("Add reason", systemImage: "plus")
                                    .font(.system(.callout, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(height: 52)
                    }
                    .buttonStyle(.plain)
                }
            }

            if addingReason {
                TextField("Why, in your words…", text: $newReasonText)
                    .textFieldStyle(.roundedBorder)
                    .focused($addFocused)
                    .submitLabel(.go)
                    .onSubmit(addCustomReason)
            }

            HStack(spacing: 12) {
                Button { proceed(reason: nil) } label: {
                    Text("Open \(target.displayName)")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)

                Button { neverMind() } label: {
                    Text("Never mind")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
            }

            // Optional, off the fast path (0005/0012): offers, never gates.
            // "Say more" lives in the center of the page now (see micButton).
            Button { showingSitWith = true } label: {
                Label("Sit with it", systemImage: "wind")
                    .font(.system(.subheadline, design: .rounded))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .sheet(isPresented: $showingJournal) {
            JournalComposer(target: isDemo ? nil : target)
        }
        .fullScreenCover(isPresented: $showingSitWith) {
            SitWithFlow(
                appName: target.displayName,
                onOpen: { showingSitWith = false; proceed(reason: nil) },
                onLeave: { showingSitWith = false; sitWithDismissed() }
            )
        }
    }

    // MARK: Outcomes

    /// Onboarding's demo runs the real UI but logs nothing and never leaves the
    /// app (0011) — so the demo doesn't pollute the mirror or deep-link away.
    private var isDemo: Bool { surface == "onboardingDemo" }

    private func proceed(reason: Reason?) {
        log(outcome: Outcome.opened, reason: reason)
        if !isDemo {
            ReflectCooldown.stamp(target.id)   // grace window regardless of deep-link (0013)
            // Deep-link back only when we know the app's scheme (0016); a tracked but
            // scheme-less app still stamps the cooldown above, then just gets out of the way.
            if target.canDeepLink, let url = URL(string: target.urlScheme) {
                openURL(url) { _ in onFinish() }
                return
            }
        }
        onFinish()
    }

    private func neverMind() {
        log(outcome: Outcome.dismissed, reason: nil)
        // Grace window so backing out doesn't loop: if you open the app yourself
        // right after, the automation re-fire is skipped instead of re-intercepting (0013).
        if !isDemo { ReflectCooldown.stamp(target.id) }
        onFinish()
    }

    /// The "sit with it" flow ended without opening — a backed-out reflection,
    /// tagged so the mirror can tell these apart (0005).
    private func sitWithDismissed() {
        let attempt = Attempt(
            target: target, reasonId: nil, reasonLabel: nil, canonicalKey: nil,
            outcome: Outcome.dismissed, startedAt: startedAt,
            secondsToDecide: Date().timeIntervalSince(startedAt), surface: "sitWith"
        )
        if !isDemo { ctx.insert(attempt); try? ctx.save(); ReflectCooldown.stamp(target.id) }
        onFinish()
    }

    /// One gesture (0003): create a canonically-tagged custom reason, persist it for
    /// next time, and select it (proceed). No-ops in the demo.
    private func addCustomReason() {
        let text = newReasonText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { addingReason = false; return }
        let reason = Reason(label: text,
                            canonicalKey: CanonicalTagger.tag(text),
                            sortOrder: (reasons.map(\.sortOrder).max() ?? 0) + 1,
                            isSeed: false)
        if !isDemo { ctx.insert(reason); try? ctx.save() }
        newReasonText = ""
        addingReason = false
        proceed(reason: reason)
    }

    private func log(outcome: String, reason: Reason?) {
        guard !isDemo else { return }   // demo never persists
        let attempt = Attempt(
            target: target,
            reasonId: reason?.id,
            reasonLabel: reason?.label,
            canonicalKey: reason?.canonicalKey,
            outcome: outcome,
            startedAt: startedAt,
            secondsToDecide: Date().timeIntervalSince(startedAt),
            surface: surface
        )
        ctx.insert(attempt)
        try? ctx.save()
    }
}

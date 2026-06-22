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
    // The mirror, exposed in the moment (0001/0005): trends for this app + each reason.
    @State private var totalTrend: [Int] = []
    @State private var trendByReason: [String: [Int]] = [:]
    // Computed once on appear — NOT in `body`. Each call fetches+aggregates every
    // attempt, so calling it per render made every tap/keystroke hit the database.
    @State private var glanceText = ""

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]
    private var showTrends: Bool { Entitlements.shared.canViewMirror && !isDemo }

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
        .task { await loadStats() }
    }

    // MARK: TOP — data takes precedence

    private var contentLayer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(target.displayName, systemImage: target.sfSymbol)
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
            Text(glanceText)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
            if showTrends, totalTrend.contains(where: { $0 > 0 }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Opens · last 3 weeks")
                        .font(.caption2).foregroundStyle(.secondary)
                    Sparkline(values: totalTrend, height: 30)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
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
                            VStack(spacing: 5) {
                                Text(reason.label)
                                    .font(.system(.callout, design: .rounded).weight(.medium))
                                    .frame(maxWidth: .infinity)
                                // Trend for this reason, right where you decide (0001/0005).
                                if showTrends, let s = trendByReason[reason.label], s.contains(where: { $0 > 0 }) {
                                    Sparkline(values: s, height: 14, tint: .secondary)
                                        .padding(.horizontal, 8)
                                }
                            }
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
            HStack(spacing: 18) {
                Button { showingSitWith = true } label: {
                    Label("Sit with it", systemImage: "wind")
                        .font(.system(.subheadline, design: .rounded))
                }
                if Entitlements.shared.canAuthor {
                    Button { showingJournal = true } label: {
                        Label("Say more", systemImage: "mic")
                            .font(.system(.subheadline, design: .rounded))
                    }
                }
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

    // MARK: Trends (the mirror, in the moment)

    /// Load the glance line + trend series OFF the main actor. The fetch and
    /// aggregation used to run synchronously on the main thread in `.task`, which
    /// froze the screen transition right as the reflection appeared. We compute on a
    /// background `ModelContext` and publish only the Sendable results back to state,
    /// so the screen swaps in immediately and the trends fill in when ready.
    @MainActor
    private func loadStats() async {
        let id = target.id
        let appName = target.displayName
        let wantTrends = showTrends
        let reasonLabels = reasons.prefix(6).map(\.label)
        let container = AppDatabase.shared.container

        let result = await Task.detached(priority: .userInitiated) {
            let ctx = ModelContext(container)
            let opens = ((try? ctx.fetch(FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.target?.id == id }))) ?? [])
                .filter { $0.outcome == Outcome.opened }

            let glance = ReflectionView.glanceLine(opens: opens, appName: appName)
            guard wantTrends else { return (glance, [Int](), [String: [Int]]()) }

            let total = ReflectionView.series(opens, days: 21)
            var byReason: [String: [Int]] = [:]
            for label in reasonLabels {
                byReason[label] = ReflectionView.series(opens.filter { $0.reasonLabel == label }, days: 14)
            }
            return (glance, total, byReason)
        }.value

        glanceText = result.0
        totalTrend = result.1
        trendByReason = result.2
    }

    /// The glanceable top line (mirrors `MirrorStats.glance`), pure over a fetched set.
    nonisolated private static func glanceLine(opens: [Attempt], appName: String) -> String {
        guard !opens.isEmpty else { return "First time reflecting on \(appName)." }
        let counts = Dictionary(grouping: opens, by: { $0.reasonLabel ?? "—" })
        if let top = counts.max(by: { $0.value.count < $1.value.count }), top.key != "—" {
            return "You usually open \(appName) when: \(top.key)."
        }
        return "\(opens.count) reflections so far on \(appName)."
    }

    /// Daily open counts over the last `days`, oldest→newest.
    nonisolated private static func series(_ items: [Attempt], days: Int) -> [Int] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let byDay = Dictionary(grouping: items, by: { cal.startOfDay(for: $0.startedAt) })
        return (0..<days).reversed().compactMap { off in
            guard let day = cal.date(byAdding: .day, value: -off, to: today) else { return nil }
            return (byDay[day] ?? []).count
        }
    }

    // MARK: Outcomes

    /// Onboarding's demo runs the real UI but logs nothing and never leaves the
    /// app (0011) — so the demo doesn't pollute the mirror or deep-link away.
    private var isDemo: Bool { surface == "onboardingDemo" }

    private func proceed(reason: Reason?) {
        log(outcome: Outcome.opened, reason: reason)
        if !isDemo, let url = URL(string: target.urlScheme) {
            ReflectCooldown.stamp(target.id)   // avoid the deep-link re-trigger loop (0013)
            openURL(url) { _ in onFinish() }
        } else {
            onFinish()
        }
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

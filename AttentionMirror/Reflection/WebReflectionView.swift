import SwiftUI
import SwiftData

/// The web reflection (0033): what "Reflect in Attention Mirror" on the Safari
/// interstitial lands on. Same question and reason grid as the app reflection,
/// resolved with web verbs — **continue to the site** (grants the grace pass
/// and hands back to Safari) or **put it down**. Logs an `Attempt` against the
/// `WebTarget` with `surface == "safariExt"` so web reaches aggregate alongside
/// app reaches in the mirror.
struct WebReflectionView: View {
    let target: WebTarget
    let returnURL: URL?
    let startedAt: Date
    var surface: String = "safariExt"
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Query(sort: \Reason.sortOrder) private var reasons: [Reason]

    @State private var addingReason = false
    @State private var newReasonText = ""
    @FocusState private var addFocused: Bool
    @State private var pendingReason: Reason?
    @State private var showingResolve = false
    @State private var resolved = false     // guards against logging the same reach twice
    @State private var reasonPickTick = 0   // 0030 — grid-level selection haptic

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ZStack {
            if showingResolve {
                resolveBody.transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                reflectionBody.transition(.opacity)
            }
        }
        .animation(.snappy, value: showingResolve)
        .overlay(alignment: .topLeading) {
            Button { closeReflection() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }

    // MARK: Question + reasons

    private var reflectionBody: some View {
        VStack(spacing: 0) {
            VStack(spacing: 28) {
                Image(systemName: "globe")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.accentColor)
                Text("Why are you opening \(target.displayName)?")
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .background(Color.platformBackground)

            VStack(spacing: 12) {
                Text("Pick a reason")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                reasonGrid
                if addingReason {
                    TextField("Why, in your words…", text: $newReasonText)
                        .textFieldStyle(.roundedBorder)
                        .focused($addFocused)
                        .submitLabel(.go)
                        .onSubmit(addCustomReason)
                }
            }
            .padding()
            .background(Color.platformBackground)
        }
    }

    private var reasonGrid: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(Array(reasons.prefix(6))) { reason in
                Button { reasonPickTick &+= 1; choose(reason) } label: {
                    GlassControl(shape: RoundedRectangle(cornerRadius: Theme.corner)) {
                        Text(reason.label)
                            .font(.system(.callout, design: .rounded).weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                }
                .buttonStyle(.plain)
            }
            if !addingReason {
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
        .sensoryFeedback(.selection, trigger: reasonPickTick)
    }

    // MARK: Resolution — continue to the site, or put it down

    private var resolveBody: some View {
        VStack(spacing: 24) {
            Spacer()
            VStack(spacing: 8) {
                Text(pendingReason?.label ?? "Noted.")
                    .font(.system(.title2, design: .rounded).weight(.bold))
                Text(todayLine)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            VStack(spacing: 10) {
                Button { proceed() } label: {
                    Label("Continue to \(target.displayName)", systemImage: "safari")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)

                Button { closeReflection() } label: {
                    Text("Put it down")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal)
        }
        .padding()
        .background(Color.platformBackground)
    }

    /// "3rd time today" — the same honest count the app reflection shows.
    private var todayLine: String {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let id = target.id
        let d = FetchDescriptor<Attempt>(
            predicate: #Predicate { $0.webTarget?.id == id && $0.startedAt >= startOfDay }
        )
        let count = ((try? ctx.fetchCount(d)) ?? 0) + 1
        switch count {
        case 1: return "First reach for \(target.displayName) today."
        default: return "Reach #\(count) for \(target.displayName) today."
        }
    }

    // MARK: Outcomes

    private func choose(_ reason: Reason?) {
        pendingReason = reason
        showingResolve = true
    }

    private func addCustomReason() {
        let text = newReasonText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { addingReason = false; return }
        let reason = Reason(label: text,
                            canonicalKey: CanonicalTagger.tag(text),
                            sortOrder: (reasons.map(\.sortOrder).max() ?? 0) + 1,
                            isSeed: false)
        ctx.insert(reason); ctx.saveRecordingFailure()
        newReasonText = ""
        addingReason = false
        choose(reason)
    }

    /// Continue: pass first, then back to Safari — with the pass in the App
    /// Group, the interstitial's visibility re-check lifts the overlay (or a
    /// reload sails through).
    private func proceed() {
        guard !resolved else { return }
        resolved = true
        log(outcome: Outcome.opened)
        WebGrace.grantPass(target.id)
        let destination = returnURL ?? URL(string: "https://\(target.host)")
        if let destination {
            openURL(destination) { _ in onFinish() }
        } else {
            onFinish()
        }
    }

    /// Chevron or "put it down": an attempt, not a confirmed open. The bounce
    /// (already stamped by the deep-link router) keeps the interstitial from
    /// instantly re-prompting if they land back on the page.
    private func closeReflection() {
        guard !resolved else { return }
        resolved = true
        log(outcome: Outcome.attempted)
        onFinish()
    }

    private func log(outcome: String) {
        let attempt = Attempt(
            target: nil,
            webTarget: target,
            reasonId: pendingReason?.id,
            reasonLabel: pendingReason?.label,
            canonicalKey: pendingReason?.canonicalKey,
            outcome: outcome,
            startedAt: startedAt,
            secondsToDecide: Date().timeIntervalSince(startedAt),
            surface: surface
        )
        ctx.insert(attempt)
        ctx.saveRecordingFailure()
    }
}

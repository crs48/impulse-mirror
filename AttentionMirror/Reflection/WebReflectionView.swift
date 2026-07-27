import SwiftUI
import SwiftData

/// The web reflection (0033; free-text 0037): what "Reflect in Attention Mirror" on
/// the Safari interstitial lands on. A free-text reflection matching the app's quick
/// flow (no reason grid), resolved with web verbs — **continue to the site** (grants
/// the grace pass and hands back to Safari) or **put it down**. Logs a `Reach`
/// against the `WebTarget` with `surface == "safariExt"` so web reaches aggregate
/// alongside app reaches in the mirror (0045).
struct WebReflectionView: View {
    let target: WebTarget
    let returnURL: URL?
    let startedAt: Date
    var surface: String = "safariExt"
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool
    @State private var reach: Reach?        // the interception, logged on appear (0045)
    @State private var resolved = false     // guards against logging the same open twice

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 24) {
                Image(systemName: "globe")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.ink)
                Text("Why are you opening \(target.displayName)?")
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .tracking(-0.4)
                    .foregroundStyle(Color.ink.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("say it however it comes out", text: $draft, axis: .vertical)
                    .font(.system(.title3, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .tint(Color.ink.opacity(0.60))     // cursor: ink 60%
                    .multilineTextAlignment(.center)
                    .lineLimit(1...6)
                    .focused($fieldFocused)
                Text(todayLine)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Color.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()

            VStack(spacing: 10) {
                Button { proceed() } label: {
                    Label("Continue to \(target.displayName)", systemImage: "safari")
                }
                .buttonStyle(.inkCapsule)

                Button("Put it down") { closeReflection() }
                    .buttonStyle(.ghost)
            }
            .padding()
        }
        .background(Color.canvas.ignoresSafeArea())   // same warm canvas as the app intercept
        .overlay(alignment: .topLeading) {
            Button { closeReflection() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Color.inkSecondary)
                    .padding(12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .tint(Color.ink)
        .task { logInterception() }
    }

    /// "3rd time today" — the same honest count the app reflection shows.
    private var todayLine: String {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let id = target.id
        let d = FetchDescriptor<Reach>(
            predicate: #Predicate { $0.webTarget?.id == id && $0.at >= startOfDay }
        )
        let count = ((try? ctx.fetchCount(d)) ?? 0) + 1
        switch count {
        case 1: return "First reach for \(target.displayName) today."
        default: return "Reach #\(count) for \(target.displayName) today."
        }
    }

    // MARK: Outcomes (0044)

    /// The reach, logged the moment the reflection appears (counts even if dismissed).
    private func logInterception() {
        guard reach == nil else { return }
        let r = Reach(webTarget: target, at: startedAt, surface: surface,
                      intercepted: true, isSensitive: target.isSensitive)
        ctx.insert(r); reach = r
        ctx.saveRecordingFailure()
    }

    /// Continue: pass first, then back to Safari — with the pass in the App Group, the
    /// interstitial's visibility re-check lifts the overlay (or a reload sails through).
    private func proceed() {
        guard !resolved else { return }
        resolved = true
        finalize(open: true)
        WebGrace.grantPass(target.id)
        let destination = returnURL ?? URL(string: "https://\(target.host)")
        if let destination {
            openURL(destination) { _ in onFinish() }
        } else {
            onFinish()
        }
    }

    /// Chevron or "put it down": keep the words, no open.
    private func closeReflection() {
        guard !resolved else { return }
        resolved = true
        finalize(open: false)
        onFinish()
    }

    /// Write the words onto the interception; if they continued, record the resolving
    /// open. There is no automation echo on the web side, so log the open directly.
    private func finalize(open: Bool) {
        guard let r = reach else { return }
        let label = trimmed.isEmpty ? nil : trimmed
        r.reflection = label
        r.inputMethod = label == nil ? nil : InputMethod.typed   // the web reflection is text only
        if open {
            let o = Open(at: Date())
            o.reach = r
            ctx.insert(o)
        }
        ctx.saveRecordingFailure()
    }
}

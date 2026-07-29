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
    var surface: String = Surface.safariExt.rawValue
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool
    @State private var reach: Reach?        // the interception, logged on appear (0045)
    @State private var resolved = false     // guards against logging the same open twice
    /// Counted ONCE, when the reach is logged (0054 review). Computing it in `body`
    /// double-counted: logging the reach re-rendered the view, and the fetch then
    /// already included the row the old code was still adding one for, so the first
    /// reach of the day announced itself as "Reach #2".
    @State private var reachesToday = 0

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 24) {
                Image(systemName: "globe")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.accentColor)
                Text("Why are you opening \(target.displayName)?")
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("say it however it comes out", text: $draft, axis: .vertical)
                    .font(.system(.title3, design: .rounded))
                    .multilineTextAlignment(.center)
                    .lineLimit(1...6)
                    .focused($fieldFocused)
                Text(todayLine)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .background(Color.platformBackground)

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
            .padding()
            .background(Color.platformBackground)
        }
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
        .task { logInterception() }
    }

    /// "3rd time today" — the same honest count the app reflection shows.
    private var todayLine: String {
        switch reachesToday {
        case ...1: return "First reach for \(target.displayName) today."
        default: return "Reach #\(reachesToday) for \(target.displayName) today."
        }
    }

    // MARK: Resolution

    /// The reach, logged the moment the reflection appears (counts even if dismissed).
    private func logInterception() {
        guard reach == nil else { return }
        let r = Reach(webTarget: target, at: startedAt, surface: surface,
                      intercepted: true)
        ctx.insert(r); reach = r
        ctx.saveRecordingFailure()
        reachesToday = countReachesToday()
    }

    /// Reaches for this site today, this one included — read after the insert, so
    /// the row above is exactly the one that makes the count honest.
    private func countReachesToday() -> Int {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let id = target.id
        let d = FetchDescriptor<Reach>(
            predicate: #Predicate { $0.webTarget?.id == id && $0.at >= startOfDay }
        )
        return (try? ctx.fetchCount(d)) ?? 1
    }

    /// Continue: pass first, then back to Safari — with the pass in the App Group, the
    /// interstitial's visibility re-check lifts the overlay (or a reload sails through).
    private func proceed() {
        guard !resolved else { return }
        resolved = true
        finalize()
        WebGrace.grantPass(target.id)
        let destination = returnURL ?? URL(string: "https://\(target.host)")
        if let destination {
            openURL(destination) { _ in onFinish() }
        } else {
            onFinish()
        }
    }

    /// Chevron or "put it down": keep the words, don't continue.
    private func closeReflection() {
        guard !resolved else { return }
        resolved = true
        finalize()
        onFinish()
    }

    /// Write the words onto the interception. Whether they continued to the site is
    /// not recorded (0054): the reach and the words are the data, not the outcome.
    private func finalize() {
        guard let r = reach else { return }
        let label = trimmed.isEmpty ? nil : trimmed
        r.reflection = label
        r.inputMethod = label == nil ? nil : InputMethod.typed.rawValue   // the web reflection is text only
        ctx.saveRecordingFailure()
    }
}

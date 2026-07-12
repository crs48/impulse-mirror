import SwiftUI

/// The home screen's "you are paused" card (0035) — the way back from a pause.
/// Deliberately loud (accent-tinted, above the list) because a forgotten pause
/// silently disables the whole product; resuming is one explicit tap, never
/// automatic (auto-resume on app-open would kill an active screen-share pause).
struct PausedBanner: View {
    let until: Date
    var onResume: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Paused \(PausePhrase.describe(until))", systemImage: "zzz")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Color.accentColor)
            Text("App opens are still counted. No reflections will appear.")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(.secondary)
            Button { onResume() } label: {
                Label("Resume reflections", systemImage: "play.fill")
                    .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.accentColor.opacity(0.12))
        )
        // No outer padding here: the list section supplies its own margins, and
        // the empty-state call site adds horizontal padding itself.
    }
}

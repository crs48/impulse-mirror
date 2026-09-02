import SwiftUI

/// The home screen's "you are paused" card (0035) — the way back from a pause.
/// Deliberately loud (accent-tinted, above the list) because a forgotten pause
/// silently disables the whole product; resuming is one explicit tap, never
/// automatic (auto-resume on app-open would kill an active screen-share pause).
struct PausedBanner: View {
    let until: Date
    /// The app this banner speaks for, or nil for the global pause — the same
    /// scope the pause drawer takes, so the two surfaces say the same sentence
    /// about the same subject (0067).
    var app: String? = nil
    var onResume: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Paused \(PausePhrase.describe(until))", systemImage: "zzz")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Color.accentColor)
            Text(PausePhrase.stillCountedNote(app: app))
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

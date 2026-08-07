import SwiftUI

/// The home screen's "you are paused" card (0035) — the way back from a pause.
/// Deliberately the loudest thing on the page, because a forgotten pause
/// silently disables the whole product; resuming is one explicit tap, never
/// automatic (auto-resume on app-open would kill an active screen-share pause).
///
/// 0068 — sand, not system blue. This is the same kind of object as the
/// intercept's mic disc: a lit sand shape on the ground with dark ink on it, so
/// it takes `noticeFill` + `onNotice` and, like every sand surface, does not
/// darken at night. The hairline is load-bearing rather than decorative: sand
/// is only 1.2:1 against the light ground, so by day the edge is what says
/// "this is a distinct thing" while the fill stays exactly the sand we chose.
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
                .font(.amLabel)
                .foregroundStyle(Tokens.onNotice)
            Text(PausePhrase.stillCountedNote(app: app))
                .font(.amFootnote)
                .foregroundStyle(Tokens.onNotice.opacity(0.65))
                // The note runs to two sentences, and inside a height-
                // constrained parent SwiftUI answers by truncating it mid-word.
                // The banner explains a state that silently disables the whole
                // product, so it gets the height it needs.
                .fixedSize(horizontal: false, vertical: true)
            Button { onResume() } label: {
                Label("Resume reflections", systemImage: "play.fill")
                    .font(.amAction)
                    .foregroundStyle(Tokens.onNotice)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Capsule().fill(Tokens.onNotice.opacity(0.10)))
            }
            .buttonStyle(.pressable)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Tokens.bannerRadius, style: .continuous)
                .fill(Tokens.noticeFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.bannerRadius, style: .continuous)
                .strokeBorder(Tokens.noticeEdge, lineWidth: 1)
        )
        // No outer padding here: the list section supplies its own margins, and
        // the empty-state call site adds horizontal padding itself.
    }
}

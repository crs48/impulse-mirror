import SwiftUI

/// The study-complete card (0082 finding 2): the ONE place the app ever
/// mentions that the user's automation now fires into silence. It stands on
/// the home from the moment the report lands (`reportReady`) until the user
/// acts — reading the report or dismissing both archive the study, so the
/// card appears once per study and never recurs (the marker is the Study
/// row's own state, never a UserDefaults latch).
///
/// Gold-accented in the onboarding board's register: this is the week's
/// finish line, not a warning.
struct StudyCompleteCard: View {
    let appName: String
    var onRead: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            Text("STUDY COMPLETE")
                .font(.amCaption.weight(.bold))
                .kerning(1.4)
                .foregroundStyle(ReportPalette.accent)
            Text(HomePhrase.completeTitle(appName: appName))
                .font(.amHeadline)
                .foregroundStyle(Tokens.textPrimary)
            Text(HomePhrase.completeBody(appName: appName))
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(HomePhrase.removeAutomationNote)
                .font(.amCaption)
                .foregroundStyle(Tokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.xs)

            PrimaryAction("Read Your Report") { onRead() }
                .padding(.top, Tokens.Space.s)
            Button("Not now") { onDismiss() }
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, minHeight: Tokens.secondaryHeight)
                .accessibilityHint("Keeps the report in your archive")
        }
        .padding(Tokens.Space.m)
        .background(
            RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                .fill(Tokens.surfaceRaised)
                .shadow(color: Tokens.cardShadow,
                        radius: Tokens.cardShadowRadius, y: Tokens.cardShadowY)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                .strokeBorder(ReportPalette.accent.opacity(0.35),
                              lineWidth: Tokens.outlineWidth)
        )
    }
}

#if DEBUG
#Preview("Complete card") {
    StudyCompleteCard(appName: "Instagram", onRead: {}, onDismiss: {})
        .padding()
        .background(Tokens.surface)
}
#endif

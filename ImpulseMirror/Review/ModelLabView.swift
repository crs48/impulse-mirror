#if DEBUG
import SwiftUI

/// Tombstone (0080 swap). The on-device Review Lab existed to A/B the card
/// deck's prose — fixture digests through N models, rated blind against the
/// template floor — and the deck is retired, so the lab went with it (along
/// with `LabRating` and its ratings store). The TypeScript bench in `lab/` is
/// the surviving prompt tool.
///
/// This stub compiles ONLY because `Settings/ProBetaSection.swift` still
/// links here, and Settings is WP9's surface, being reworked in parallel —
/// this PR must not touch it. Delete this file together with that row at
/// WP9 integration.
struct ModelLabView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Review Lab retired", systemImage: "flask")
        } description: {
            Text("The card deck is gone (0080). Prompt work moved to the TypeScript bench in lab/.")
        }
        .navigationTitle("Review Lab")
        .inlineNavigationTitle()
    }
}
#endif

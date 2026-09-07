import SwiftUI

/// A plain, icon-less row for a searchable, alphabetically-sectioned catalog
/// (0088 review): the name, and whatever trailing content the screen needs.
///
/// Deliberately not `AppRow`. Dropped the leading letter avatar `AppRow`
/// always draws, on the same reasoning that removed the SF Symbol icon this
/// row's rows carried before it (Ananta, 0088): a row in a list sorted and
/// sectioned by first letter already says that letter twice over — the
/// section header above it, and the avatar repeating it inside every row
/// beneath. In a *curated* list (the home's mirror card, onboarding's
/// five-app shortlist) the letter is real information, since neither is
/// alphabetical; in a 145-row A-Z catalog it was decoration with nowhere new
/// to point. `AppRow` itself is unchanged and keeps its chip everywhere it
/// already appears — this is a second, narrower row for the two screens that
/// browse the full catalog: `TrackedAppsView` and `OnboardingAppBrowser`.
struct CatalogRow<Trailing: View>: View {
    let name: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: Tokens.Space.m) {
            Text(name)
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
            Spacer(minLength: Tokens.Space.s)
            trailing()
        }
        // Leading only at `catalogRowInset` — a touch past the section
        // headers' own `Tokens.gutter`, so the row text doesn't sit flush
        // against the header above it (Ananta, 0088 review). Trailing stays
        // at the plain gutter; callers add clearance for the index rail on
        // top of that themselves, same as the divider does.
        .padding(.leading, Tokens.catalogRowInset)
        .padding(.trailing, Tokens.gutter)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }
}

extension CatalogRow where Trailing == EmptyView {
    /// Name only — `OnboardingAppBrowser`'s shape, where picking a row is the
    /// only thing it does and there is nothing to report on its trailing edge.
    init(name: String) {
        self.init(name: name) { EmptyView() }
    }
}

extension CatalogRow: Equatable where Trailing == EmptyView {
    /// Safe precisely because it's scoped to `Trailing == EmptyView`: in that
    /// specialization the trailing closure never varies (it can only ever
    /// produce `EmptyView`), so `name` really is the row's entire displayed
    /// state. `OnboardingAppBrowser` is this specialization's only caller.
    /// The general `CatalogRow<Trailing>` stays non-`Equatable` — a closure
    /// isn't comparable, and `TrackedAppsView`'s status-bearing rows use
    /// their own dedicated `EquatableCatalogAppRow` instead, which compares
    /// on plain values rather than trying to compare view content at all.
    static func == (lhs: CatalogRow, rhs: CatalogRow) -> Bool {
        lhs.name == rhs.name
    }
}

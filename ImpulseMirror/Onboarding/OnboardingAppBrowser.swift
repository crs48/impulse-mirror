import SwiftUI

/// The full catalog, browsable from onboarding's shortlist (0088): a link
/// under the five-app picker opens this sheet, and choosing a row hands the
/// entry back to `OnboardingPickerView` exactly the way choosing from the
/// shortlist does — through the same `onContinue(MirrorCreation.track(...))`
/// call, so onboarding's own state machine cannot tell the two apart.
///
/// Deliberately **not** `TrackedAppsView` reused as-is. Every row there
/// routes through `open()`, which tracks or retracks a `Target` and presents
/// its own setup cover or manage sheet — correct for the home and Settings,
/// wrong here, where nothing is tracked yet and onboarding's own Shortcuts
/// walk (reached through `OnboardingPickerView`'s own "Continue") is the one
/// that must run next. This screen only browses: pick a name, hand back the
/// `SchemeRegistry.Entry`, done — no `Target`, no side effects of its own.
///
/// The scroll/search/index-rail structure below mirrors `TrackedAppsView`'s
/// on purpose — same 220-row problem, same 0061 answer — but carries none of
/// its tracked-state machinery: `SchemeRegistry.known` is a `static let`, so
/// there is nothing here that needs caching the way `TrackedAppsView.rows`
/// once did.
struct OnboardingAppBrowser: View {
    var onSelect: (SchemeRegistry.Entry) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private enum Anchor { static let top = "top" }
    private static let indexWidth: CGFloat = 22

    private var showsIndex: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var groups: [(title: String, rows: [SchemeRegistry.Entry])] {
        AppSearch.sections(SchemeRegistry.known, name: \.name, query: query)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ZStack(alignment: .trailing) {
                    ScrollView {
                        // No Card — same reasoning as `TrackedAppsView`: 220
                        // rows in ~27 groups makes a box-per-section a
                        // drumbeat. A plain list with hairlines is what a
                        // long index wants.
                        LazyVStack(alignment: .leading, spacing: 0) {
                            Color.clear.frame(height: 0).id(Anchor.top)
                            ForEach(groups, id: \.title) { section in
                                Section {
                                    ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, entry in
                                        Button {
                                            onSelect(entry)
                                            dismiss()
                                        } label: {
                                            // 0088 review — `CatalogRow`, not
                                            // `AppRow`: see that type's doc
                                            // for why an alphabetically
                                            // sectioned catalog drops the
                                            // letter avatar `AppRow` always
                                            // draws. `.equatable()` — try #1
                                            // against the search lag: a row
                                            // whose name didn't change since
                                            // last render skips SwiftUI's
                                            // re-diff entirely. Safe here
                                            // specifically because this is
                                            // `CatalogRow`'s `Trailing ==
                                            // EmptyView` shape, where name is
                                            // the row's entire displayed
                                            // state — see that conformance's
                                            // own doc before reusing this on
                                            // a row with real trailing content.
                                            CatalogRow(name: entry.name)
                                                .equatable()
                                        }
                                        .buttonStyle(.plain)
                                        if index < section.rows.count - 1 {
                                            CardDivider(inset: Tokens.catalogRowInset)
                                                .padding(.trailing, showsIndex ? Self.indexWidth : 0)
                                        }
                                    }
                                } header: {
                                    SectionLabel(section.title, tone: .strong)
                                        .padding(.top, Tokens.Space.l)
                                        .padding(.bottom, Tokens.Space.xs)
                                        .padding(.leading, Tokens.gutter)
                                        .padding(.trailing, Tokens.gutter + (showsIndex ? Self.indexWidth : 0))
                                        .id(section.title)
                                }
                            }
                            if groups.isEmpty {
                                Text("No apps match \u{201C}\(query)\u{201D}.")
                                    .font(.amBody)
                                    .foregroundStyle(Tokens.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, Tokens.gutter)
                                    .padding(.top, Tokens.Space.xl)
                            }
                        }
                        .padding(.bottom, Tokens.Space.l)
                    }

                    if showsIndex {
                        SectionIndexBar(letters: groups.map(\.title)) { letter in
                            proxy.scrollTo(letter, anchor: .top)
                        }
                        .padding(.trailing, 2)
                    }
                }
                .background(Tokens.surface.ignoresSafeArea())
                .searchable(text: $query, prompt: "Search apps")
                .onChange(of: query) { _, _ in
                    proxy.scrollTo(Anchor.top, anchor: .top)
                }
            }
            .navigationTitle("Choose an App")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

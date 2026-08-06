import SwiftUI
import SwiftData

/// The mirror catalog (0016/0031): every app you can create a mirror for, and
/// the handful you already have.
///
/// Called "Add a mirror" rather than "Apps you track" (2026-08-04). The old
/// title described the minority of its own contents — nearly every row is an
/// app you do *not* track — and "track" was implementation language leaking
/// out: `isTracked` is the flag, "mirror" is the thing the user has. The rest
/// of the product already says mirror, on the home screen and in the intercept.
///
/// Tapping a row tracks the app if needed and routes into its setup card
/// ([`AppSetupView`](../Help/AppSetupView.swift)) — tracking leads into setup, it isn't
/// just a checkmark. Untracking is soft: the row and history are kept, the app
/// just drops from the mirror and its generated action goes away; re-tracking restores
/// it.
///
/// 0061 — search-first, on the design system. The row swipe went with the
/// `List`: `.swipeActions` has no equivalent in a `ScrollView`, and untracking
/// already has a more discoverable home on the setup card, which is one tap
/// from any tracked row. Search is the point of the rebuild — the catalog is
/// about to grow past what anyone will scroll. The apps on offer are [`SchemeRegistry.known`](../Core/SchemeRegistry.swift) and
/// nothing else (0059) — plus whatever custom targets a pre-0059 build already created,
/// which are grandfathered (see `rows`).
///
/// Reusable from Settings and onboarding — embed it; the host provides navigation.
struct TrackedAppsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    @State private var setupTarget: Target?

    @State private var query = ""
    /// 0065 — the app request sheet.
    @State private var requesting = false

    /// Anchor for the scroll reset below.
    private enum Anchor { static let top = "top" }

    /// True while browsing, false while searching — the rail only makes sense
    /// over an A-Z list.
    private var showsIndex: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// What the rail occupies on the trailing edge: its own width plus a gap.
    /// The content is inset by this so a row's status chip never ends up
    /// underneath the letters.
    private static let indexWidth: CGFloat = 22

    var body: some View {
        // Hoisted above the ZStack so the scroll and the rail share one
        // evaluation. `groups` sorts and buckets all 220 rows; asking for it
        // in both places walked the catalog twice per keystroke.
        let sections = groups
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                ScrollView {
                    // Headers scroll rather than pin. Pinning needs an opaque
                    // background to stop rows showing through the sticky strip,
                    // and that strip then sits directly under a *translucent*
                    // navigation bar — so content stays visible above the
                    // header while being hidden behind it, and each section
                    // swap flickers at the seam. The letter rail is what pinned
                    // headers were there for anyway: it answers "where am I"
                    // without a strip that has to be painted over the scroll.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id(Anchor.top)
                        ForEach(sections, id: \.title) { section in
                            Section {
                                // No Card. A card earns its keep on the home
                                // screen, where three rows are one group worth
                                // drawing a box around. Here there are 220 rows
                                // in 27 groups, and the boxes become a drumbeat:
                                // two corner radii and 12pt of padding per
                                // section, which is most of the air between the
                                // letters and the apps. A plain list with
                                // hairlines is what a long index wants.
                                ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                                    Button { open(row) } label: { appRow(row) }
                                        .buttonStyle(.plain)
                                    if index < section.rows.count - 1 {
                                        CardDivider(inset: Tokens.rowDividerInset)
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
                        if sections.isEmpty {
                            Text("No apps match \u{201C}\(query)\u{201D}.")
                                .font(.amBody)
                                .foregroundStyle(Tokens.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, Tokens.gutter)
                                .padding(.top, Tokens.Space.xl)
                        }
                        // 0065 — the request valve, at the bottom of EVERY
                        // list: the failed search, the search that returned
                        // three apps that were not the one meant, and the full
                        // browse. One placement rule rather than an affordance
                        // that appears only on zero results, because "these are
                        // not it" is as common a dead end as "there are none".
                        //
                        // 0059 declined a request surface and 0061 re-declined
                        // it at 145 apps. This reverses both (Ananta, 0065).
                        // The catalog is still the ceiling; what changed is
                        // that we now hear which apps are outside it, and the
                        // wishlist gives those requests somewhere to land.
                        requestRow
                    }
                    .padding(.bottom, Tokens.Space.l)
                }

                // Hidden while searching: the results are one short list, and
                // an A-Z rail over three rows is furniture pretending to be a
                // control.
                if showsIndex {
                    SectionIndexBar(letters: sections.map(\.title)) { letter in
                        proxy.scrollTo(letter, anchor: .top)
                    }
                    .padding(.trailing, 2)
                }
            }
            .background(Tokens.surface.ignoresSafeArea())
            .searchable(text: $query, prompt: "Search apps")
            // Reset to the top whenever the results change. Without this the
            // scroll offset survives the query: search from halfway down a
            // 220-app list and the matching rows render above the viewport, so
            // a working search looks like it found nothing.
            .onChange(of: query) { _, _ in
                proxy.scrollTo(Anchor.top, anchor: .top)
            }
            .navigationTitle("Add a mirror")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $setupTarget) { target in
                NavigationStack {
                    AppSetupView(target: target,
                                 onDone: { setupTarget = nil },
                                 onUntrack: {
                                     target.isTracked = false
                                     Target.pruneResidue(for: target.id)
                                     ctx.saveRecordingFailure()
                                     setupTarget = nil
                                 })
                        .navigationTitle("Set up \(target.displayName)")
                        .inlineNavigationTitle()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Close") { setupTarget = nil } }
                        }
                }
            }
            // 0065 — pre-filled from the search that failed, so the common
            // case is a confirmation rather than a second round of typing.
            .sheet(isPresented: $requesting) {
                AppRequestSheet(initialName: trimmedQuery) { requesting = false }
                    .compatDetents([.medium])
            }
        }
    }

    /// The request affordance (0065). Labelled with the query when there is
    /// one, so it reads as an answer to what the user just typed rather than a
    /// generic row, and the sheet opens with that text already in the field.
    private var requestRow: some View {
        Button { requesting = true } label: {
            HStack(spacing: Tokens.Space.m) {
                Image(systemName: "plus.bubble")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .foregroundStyle(Tokens.textSecondary)
                Text(trimmedQuery.isEmpty
                     ? "Request an app"
                     : "Request \u{201C}\(trimmedQuery)\u{201D}")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer(minLength: Tokens.Space.s)
            }
            .padding(.leading, Tokens.gutter)
            .padding(.trailing, Tokens.gutter + (showsIndex ? Self.indexWidth : 0))
            .frame(minHeight: Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, Tokens.Space.l)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One catalog row. Keeps the SF Symbol (0061: iconography is design's
    /// call, later) and the existing status chip; only the container changed.
    private func appRow(_ row: Row) -> some View {
        HStack(spacing: Tokens.Space.m) {
            // Resolved here, not in `rows`: this runs for the rows actually
            // drawn, where building the Row list runs for all 220.
            Image(systemName: SchemeRegistry.displaySymbol(row.symbol,
                                                           fallback: row.fallbackSymbol))
                .font(.title3)
                .frame(width: 44, height: 44)
                .foregroundStyle(row.isTracked ? Tokens.textPrimary : Tokens.textSecondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                // 0065 — why this row answered to what was typed. Searching
                // "Twitter" and getting a row called "X" is only reassuring if
                // the row says so.
                if let alias = AppSearch.matchedAlias(name: row.name,
                                                      aliases: row.aliases,
                                                      query: query) {
                    Text(alias)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                }
            }
            Spacer(minLength: Tokens.Space.s)
            status(row)
        }
        .padding(.leading, Tokens.gutter)
        .padding(.trailing, Tokens.gutter + (showsIndex ? Self.indexWidth : 0))
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }

    // MARK: Grouping and search

    /// Alphabetical sections, or one ranked list while searching. The logic
    /// is `AppSearch.sections` so it can be tested without SwiftData.
    private var groups: [(title: String, rows: [Row])] {
        // Searching reads name + aliases; browsing still reads the name alone,
        // so an alias can never mint a second letter section (0065).
        AppSearch.sections(rows, name: \.name,
                           terms: { [$0.name] + $0.aliases }, query: query)
    }

    private func rank(_ rows: [Row], for query: String) -> [Row] {
        AppSearch.rank(rows, key: \.name, for: query)
    }

    /// Data-driven per-app status (0031): a "Test" chip until the automation fires,
    /// then "✓ working". Untracked apps show an add affordance.
    @ViewBuilder
    private func status(_ row: Row) -> some View {
        if !row.isTracked {
            Image(systemName: "plus.circle").foregroundStyle(Tokens.textTertiary)
        } else if let t = row.target, AutomationVerification.hasFired(targetId: t.id) {
            Label("Working", systemImage: "checkmark.seal.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption).foregroundStyle(.green)
        } else {
            Text("Test")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                .foregroundStyle(Color.accentColor)
        }
    }

    // MARK: Rows

    /// A unified, stable row: every known app plus any custom targets a pre-0059 build
    /// created. That second group is the **grandfathering clause** (0059), not an
    /// oversight: the form that made them is gone, but the apps themselves are the
    /// user's, with the user's reflections attached, so they keep their row, their
    /// history, and their automation.
    private struct Row: Identifiable {
        /// Catalog rows key on the app **name**; grandfathered ones key on the
        /// target's UUID (0061).
        ///
        /// Not the scheme, which was the natural key while every entry had one:
        /// the catalog now explicitly permits a schemeless app — it still
        /// tracks, charts, and reviews, only the "Open" shortcut is missing —
        /// and two of those would collide on the empty string. Names are unique
        /// across the catalog by test; they are *not* unique against a
        /// grandfathered target that happens to share one, which is why those
        /// use a UUID instead.
        let id: String
        let name: String
        /// The **authored** symbol, not the resolved one. Resolution is a
        /// display concern (`SchemeRegistry.displaySymbol`) and depends on the
        /// running OS; persisting its result would freeze a degraded icon into
        /// the target forever, on a phone that may later be updated.
        let symbol: String
        let fallbackSymbol: String
        let scheme: String
        let isTracked: Bool
        let target: Target?     // the backing target, if one exists yet
        /// Other names this app answers to (0065). Search reads them; the
        /// letter rail and the browse sort never do, so X stays under X.
        var aliases: [String] = []

        /// A grandfathered target's symbol was chosen by the user in a form
        /// that no longer exists, so there is no category to fall back to.
        static let grandfatheredFallback = "app"
    }

    private var rows: [Row] {
        var byScheme: [String: Target] = [:]
        for t in targets where !t.urlScheme.isEmpty { byScheme[t.urlScheme] = t }

        var seen = Set<String>()
        var result: [Row] = []

        // 1) Known apps, in registry order — checked if a tracked target exists.
        for entry in SchemeRegistry.known {
            let scheme = SchemeRegistry.normalize(entry.scheme)
            seen.insert(scheme)
            let t = byScheme[scheme]
            result.append(Row(id: entry.name, name: entry.name,
                              symbol: entry.symbol,
                              fallbackSymbol: entry.category.fallbackSymbol,
                              scheme: scheme, isTracked: t?.isTracked ?? false, target: t,
                              aliases: entry.aliases))
        }
        // 2) Grandfathered custom targets not represented by a known entry (0059).
        //
        // Keyed by the target's UUID, never its name. Grandfathering dedupes by
        // *scheme*, so a pre-0059 custom app called "Reddit" with its own scheme
        // survives this filter and would collide with the catalog's Reddit now
        // that catalog rows are keyed by name — the same duplicate-id fault the
        // name change was made to fix, arriving from the other direction. Two
        // rows with one label is a cosmetic oddity; two rows with one id is
        // SwiftUI dropping one.
        for t in targets where !seen.contains(t.urlScheme) {
            result.append(Row(id: t.id.uuidString,
                              name: t.displayName, symbol: t.sfSymbol,
                              fallbackSymbol: Row.grandfatheredFallback,
                              scheme: t.urlScheme, isTracked: t.isTracked, target: t))
        }
        return result
    }

    /// Tap: track the app if needed, then route into its setup card — tracking must
    /// lead into setup, not just flip a checkmark (0031).
    private func open(_ row: Row) {
        // 0059 — the onboarding funnel's key step. This lived in the deleted custom-app
        // form, which meant it only ever fired for the rare user whose *first* app was
        // a custom one. Read before the insert, and sent only once the save succeeds:
        // a conversion we report but did not persist is worse than one we miss. The
        // event carries no app name — see AnalyticsEvent.
        let isFirst = targets.isEmpty
        let target: Target
        if let t = row.target {
            if !t.isTracked { t.isTracked = true }
            target = t
        } else {
            // First time tracking a known app: create its target.
            target = Target(displayName: row.name,
                            urlScheme: row.scheme,
                            sfSymbol: row.symbol,
                            sortOrder: targets.count)
            ctx.insert(target)
        }
        ctx.saveRecordingFailure()
        if isFirst { UsageAnalytics.shared.send(.firstTargetAdded) }
        setupTarget = target
    }

    /// Soft untrack — keeps the row + history, drops the app from the picker (and from
    /// the action's App-field suggestions).
    private func untrack(_ row: Row) {
        guard let t = row.target else { return }
        t.isTracked = false
        Target.pruneResidue(for: t.id)
        ctx.saveRecordingFailure()
    }
}

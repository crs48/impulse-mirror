import SwiftUI
import SwiftData

/// The mirror catalog (0016/0031): every app you can create a mirror for, and
/// the handful you already have.
///
/// Called "Add a Mirror" rather than "Apps you track" (2026-08-04; title-cased
/// with every other navigation title on 2026-08-07). The old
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
/// **0088 — back on `List`, for a different reason than 0061 left it.** A
/// `LazyVStack` never reuses a row once built; every name search brings newly
/// into view is a fresh SwiftUI view from nothing, which is where a real
/// device traced this screen's search lag to. `List` is SwiftUI's own
/// wrapper around a real `UITableView`/`UICollectionView` and gets that reuse
/// for free. The row swipe stays gone regardless — that was never about
/// which container this screen used, it was `AppSetupView`'s untrack row
/// being the more discoverable home, and nothing here reopens `.swipeActions`.
/// `Section(header:)` stays unused too, on purpose: `List` pins section
/// headers, and this screen's headers are meant to scroll past like every
/// other row (see `body`'s own comment on this).
///
/// Reusable from Settings and onboarding — embed it; the host provides navigation.
struct TrackedAppsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    @State private var setupTarget: Target?
    @State private var manageTarget: Target?
    // 0078 review — the arrival problem: an intent-driven reflection presents
    // at the ROOT, and a root cover cannot present while this view's own
    // cover or sheet occupies the chain (the step-7 test creates exactly that
    // state). When a reflection begins, this view stands down.
    @State private var reflectionRouter = ReflectionRouter.shared
    /// Whether the setup cover offers the remove row: true only for a mirror
    /// that already existed before the tap. A mirror being *created* has
    /// nothing to remove yet, and the row read as an exit from a task barely
    /// started (Ananta, 2026-08-24) — onboarding's setup has never had one.
    @State private var setupShowsUntrack = false
    /// 0088 — the setup cover was closed and this screen should go with it.
    /// Held rather than acted on so the dismissal happens in `onDismiss`,
    /// after the cover has gone: same reason as `MirrorView`'s
    /// `pendingRemoval`, where dismissing the host from inside the presented
    /// view's own callback raced the drawer's dismissal.
    @State private var pendingDismiss = false

    /// 0088 — close this screen when the setup cover closes, rather than
    /// returning to the catalog behind it. True only from the home's add
    /// sheet, where the user came to make one mirror: leaving them standing in
    /// a 220-app list cost two dismissals to get back. Settings keeps the
    /// default — it *pushes* this view, so the catalog is the destination
    /// there and popping it would be a surprise.
    ///
    /// **Keyed on Close, not on finishing**, and that is forced rather than
    /// chosen. `AppSetupView` fixes the guide's chrome to
    /// `.underNavigationBar`, and the guide's only caller of `onDone` is a
    /// footer button that renders solely under `.standalone` — the onboarding
    /// shape. So no "the walk finished" signal reaches this screen at all, and
    /// Close is the cover's one exit. The consequence is honest enough to
    /// keep: the mirror is created at tap time either way, so someone who
    /// backs out half-built still added what they came for and still wants the
    /// home. The first cut of this hung off `onDone` and therefore did
    /// nothing.
    var dismissesAfterSetup = false

    @State private var query = ""

    /// 0088 — the catalog, built once instead of on every body evaluation.
    ///
    /// `rows` used to be a computed property, so each pass rebuilt all ~145
    /// rows: a `normalize` call and a `Row` allocation per catalog entry, plus
    /// the dictionary of tracked targets. SwiftUI evaluates `body` on every
    /// keystroke, so that whole walk ran per typed character, and
    /// `AppSearch.sections` then sorted and bucketed the result on top of it.
    /// Measured at 3.68x a shape-matched catalog-free screen where it had been
    /// ~2.3x when the guard was written (`AddScreenRenderTests`).
    ///
    /// None of it depends on the query — only on `targets` — so it is rebuilt
    /// when the tracked set changes and read the rest of the time. Searching
    /// now costs one ranking pass over an array that already exists.
    @State private var catalogRows: [Row] = []

    /// The A-Z sectioning of `catalogRows`, cached for the same reason: while
    /// browsing (the common case, and every scroll) the grouping is invariant,
    /// so re-sorting 145 rows per body bought nothing.
    @State private var browseSections: [(title: String, rows: [Row])] = []

    /// What a rebuild keys on. Cheap to compute per body — the user's tracked
    /// targets are a handful of rows, not the catalog — and it changes exactly
    /// when a row's appearance here would: tracked or not, and which scheme it
    /// claims. `targets` itself is a SwiftData array whose identity churns.
    ///
    /// A hash, not a `[String]` (review pass, 0088): SwiftUI reads this every
    /// body evaluation to feed `onChange`'s equality check, and the original
    /// per-target string interpolation allocated a `String` per tracked app,
    /// every render, only to be thrown away as soon as the comparison
    /// finished. `Hasher` combines the same three fields without allocating.
    private var targetsSignature: Int {
        var hasher = Hasher()
        for t in targets {
            hasher.combine(t.id)
            hasher.combine(t.isTracked)
            hasher.combine(t.urlScheme)
        }
        return hasher.finalize()
    }

    private func rebuildCatalog() {
        catalogRows = buildRows()
        browseSections = AppSearch.sections(catalogRows, name: \.name, query: "")
    }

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

    /// One row's List chrome stripped to nothing, so it reads exactly like
    /// the flat, hairline-divided rows this screen always drew (0088 review —
    /// the List migration). Applied to every row-shaped thing in the list:
    /// the scroll-to-top anchor, headers, app rows, dividers, the empty state.
    private func plainRow<V: View>(_ content: V) -> some View {
        content
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Tokens.surface)
    }

    var body: some View {
        // Hoisted above the ZStack so the scroll and the rail share one
        // evaluation. `groups` sorts and buckets all 220 rows; asking for it
        // in both places walked the catalog twice per keystroke.
        let sections = groups
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                // `List`, not `ScrollView` + `LazyVStack` (0088 review): a
                // `LazyVStack` never reuses a row once built, so a search
                // that brings 24 never-before-seen names on screen builds 24
                // new SwiftUI views from nothing; `List` is SwiftUI's own
                // wrapper around a real `UITableView`/`UICollectionView` and
                // gets that reuse for free.
                //
                // Deliberately NOT `Section(header:)`, even though these are
                // sections. A `List` pins section headers — the exact thing
                // the comment this replaced spent a paragraph avoiding
                // ("pinning needs an opaque background to stop rows showing
                // through the sticky strip... each section swap flickers at
                // the seam"). Headers are plain rows instead, interleaved
                // with their own section's app rows inside one flat
                // `ForEach`, so they scroll like every other row and never
                // pin. Nothing about `List`'s reuse benefit needs `Section`
                // grouping — it virtualizes per row regardless.
                List {
                    plainRow(Color.clear.frame(height: 0))
                        .id(Anchor.top)
                    ForEach(sections, id: \.title) { section in
                        plainRow(
                            SectionLabel(section.title, tone: .strong)
                                .padding(.top, Tokens.Space.l)
                                .padding(.bottom, Tokens.Space.xs)
                                .padding(.leading, Tokens.gutter)
                                .padding(.trailing, Tokens.gutter + (showsIndex ? Self.indexWidth : 0))
                        )
                        .id(section.title)
                        ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                            plainRow(
                                Button { open(row) } label: { appRow(row) }
                                    .buttonStyle(.plain)
                            )
                            if index < section.rows.count - 1 {
                                // 0088 review — no leading chip to clear any
                                // more; the inset lines up with the row's own
                                // text, which is exactly what
                                // `catalogRowInset` is.
                                plainRow(
                                    CardDivider(inset: Tokens.catalogRowInset)
                                        .padding(.trailing, showsIndex ? Self.indexWidth : 0)
                                )
                            }
                        }
                    }
                    if sections.isEmpty {
                        plainRow(
                            Text("No apps match \u{201C}\(query)\u{201D}.")
                                .font(.amBody)
                                .foregroundStyle(Tokens.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, Tokens.gutter)
                                .padding(.top, Tokens.Space.xl)
                        )
                    }
                    // The old ScrollView's trailing `.padding(.bottom,
                    // Tokens.Space.l)`, now a spacer row: List's own bottom
                    // inset doesn't match this screen's own spacing scale.
                    plainRow(Color.clear.frame(height: Tokens.Space.l))
                }
                .listStyle(.plain)
                // The List's own chrome, not a per-row one: without this the
                // system list background shows through everywhere `plainRow`
                // didn't already paint over it (the very top and bottom
                // insets List still reserves for itself).
                .scrollContentBackground(.hidden)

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
            .navigationTitle("Add a Mirror")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            // 0088 — the only thing that rebuilds the catalog. `initial: true`
            // seeds it, so there is no separate seeding path to keep in step.
            //
            // This does mean the genuine first pass builds the rows twice: the
            // `groups` fallback builds them to avoid an empty frame, and this
            // fires immediately after. One extra build per screen open is a
            // few milliseconds and buys a much simpler invalidation story.
            // Note it also makes `AddScreenRenderTests`'s steady-state ratio
            // read WORSE than before this optimisation (4.05 vs 3.68): that
            // harness builds a fresh view for every sample, so every sample is
            // a first pass and none of them can ever see the cache. The cache
            // is for a live screen being typed into, which that test does not
            // model.
            .onChange(of: targetsSignature, initial: true) { _, _ in rebuildCatalog() }
            // A full-screen cover, not a sheet (0078 device feedback,
            // 2026-08-24): the accordion is a screen the user flips open and
            // returns to while building the automation, and doing that inside
            // a drag-dismissable, rubber-banding sheet felt unheld — a drawer
            // inside a drawer. Full screen is also what onboarding shows, so
            // the one setup surface now *presents* the same everywhere too.
            .onChange(of: reflectionRouter.pending) { _, pending in
                if pending != nil {
                    setupTarget = nil
                    manageTarget = nil
                }
            }
            .compatFullScreenCover(item: $setupTarget) {
            if pendingDismiss {
                pendingDismiss = false
                dismiss()
            }
        } content: { target in
                NavigationStack {
                    // `onDone` cannot fire from this host — see
                    // `dismissesAfterSetup`. Kept because the parameter is
                    // required, and left doing the obvious thing so it stays
                    // correct if the guide ever gains a finish action here.
                    AppSetupView(target: target,
                                 onDone: { setupTarget = nil },
                                 onUntrack: setupShowsUntrack ? {
                                     // 0088 review — this is an exit from the
                                     // cover exactly like Close below, and
                                     // must be wired the same way: untracking
                                     // from the home's add sheet is "done"
                                     // too, not just closing without acting.
                                     pendingDismiss = dismissesAfterSetup
                                     untrackFromSetup(target)
                                     setupTarget = nil
                                 } : nil)
                        .navigationTitle("Set Up \(target.displayName)")
                        .inlineNavigationTitle()
                        .toolbar {
                            // 0088 — the cover's only exit, so this is where
                            // the home's sheet learns it is done.
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") {
                                    pendingDismiss = dismissesAfterSetup
                                    setupTarget = nil
                                }
                            }
                        }
                }
            }
            // A working mirror gets the short manage sheet instead: one fact,
            // one act, no instructions. Medium detent — it is a glance, and
            // the catalog staying visible behind it says "nothing left to do".
            //
            // 0088 review — this whole sheet had no `pendingDismiss` wiring at
            // all: re-picking an app that's already tracked and already
            // verified routes here (`open()`), not to the setup cover, so the
            // Close-button fix above never covered it. `onDismiss` is native
            // `.sheet` API here (unlike the cover, this isn't a
            // `fullScreenCover`/`compatFullScreenCover`), so no PlatformCompat
            // change is needed — only the same pendingDismiss pattern.
            .sheet(item: $manageTarget) {
                if pendingDismiss {
                    pendingDismiss = false
                    dismiss()
                }
            } content: { target in
                NavigationStack {
                    MirrorManageView(target: target,
                                     onUntrack: {
                                         pendingDismiss = dismissesAfterSetup
                                         untrackFromSetup(target)
                                         manageTarget = nil
                                     })
                        .navigationTitle(target.displayName)
                        .inlineNavigationTitle()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") {
                                    pendingDismiss = dismissesAfterSetup
                                    manageTarget = nil
                                }
                            }
                        }
                }
                .compatDetents([.medium])
            }
        }
    }

    /// One catalog row (0088 review): `CatalogRow`, not `AppRow` — see that
    /// type's doc for why this list dropped its icon. The status chip is the
    /// only thing that varies per row here now.
    ///
    /// `EquatableCatalogAppRow`, not a plain `CatalogRow` call, is the
    /// cheapest thing tried against the remaining search lag (0088, "try #1
    /// first" — see `RowStatus` for why this is safe rather than a
    /// structural change in disguise).
    private func appRow(_ row: Row) -> some View {
        EquatableCatalogAppRow(name: row.name, status: rowStatus(row))
            .equatable()
            .padding(.trailing, showsIndex ? Self.indexWidth : 0)
    }

    /// The catalog row's content, `Equatable` (0088 review, "try #1 first"):
    /// two consecutive body evaluations that would draw the same name and the
    /// same status get to skip SwiftUI re-diffing that row at all. Plain
    /// value inputs only (`String`, `RowStatus`) so `==` is trivial and free
    /// — no `Row`, no `Target`, nothing that would make comparing two rows
    /// itself the expensive part.
    private struct EquatableCatalogAppRow: View, Equatable {
        let name: String
        let status: RowStatus

        var body: some View {
            CatalogRow(name: name) {
                switch status {
                case .untracked:
                    EmptyView()
                case .working:
                    Label("Working", systemImage: "checkmark.seal.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.caption).foregroundStyle(.green)
                case .testing:
                    Text("Test")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }

    // MARK: Grouping and search

    /// Alphabetical sections, or one ranked list while searching. The logic
    /// is `AppSearch.sections` so it can be tested without SwiftData.
    private var groups: [(title: String, rows: [Row])] {
        // The very first body evaluation runs before `onChange(initial:)`, so
        // the caches are still empty there. Build directly rather than render
        // an empty catalog for a frame — which reads as "No apps match" on a
        // screen that has 145 of them.
        guard !catalogRows.isEmpty else {
            return AppSearch.sections(buildRows(), name: \.name, query: query)
        }
        // Browsing reuses the cached grouping; searching ranks the cached rows.
        // Either way nothing walks `SchemeRegistry.known` here any more.
        return showsIndex ? browseSections
                          : AppSearch.sections(catalogRows, name: \.name, query: query)
    }

    private func rank(_ rows: [Row], for query: String) -> [Row] {
        AppSearch.rank(rows, key: \.name, for: query)
    }

    /// A row's status, as data rather than a view (0088 review). Exists so
    /// `EquatableCatalogAppRow` below has something plain and `Equatable` to
    /// compare two rows on — `some View` can't be compared for equality, but
    /// this enum can.
    private enum RowStatus: Equatable {
        case untracked
        case testing
        case working
    }

    /// Data-driven per-app status (0031): a "Test" chip until the automation fires,
    /// then "✓ working". Untracked apps show nothing at all (2026-08-07): the
    /// whole row is already the button, and a plus glyph repeated down 190 rows
    /// reads as furniture rather than as an invitation. The trailing edge carries
    /// only the two states that are actually news.
    ///
    /// The live lookup (`AutomationVerification.hasFired`) lives here, same as
    /// always — this still runs on every body evaluation, exactly like before.
    /// `.equatable()` was never about skipping this cheap check; it is about
    /// skipping the SwiftUI-internal work of re-diffing a row whose *result*
    /// did not change, which is what turning that result into a plain,
    /// comparable enum makes possible.
    private func rowStatus(_ row: Row) -> RowStatus {
        guard row.isTracked else { return .untracked }
        if let t = row.target, AutomationVerification.hasFired(targetId: t.id) {
            return .working
        }
        return .testing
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
        let scheme: String
        let isTracked: Bool
        let target: Target?     // the backing target, if one exists yet
    }

    private func buildRows() -> [Row] {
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
                              scheme: scheme, isTracked: t?.isTracked ?? false, target: t))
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
                              name: t.displayName,
                              scheme: t.urlScheme, isTracked: t.isTracked, target: t))
        }
        return result
    }

    /// Tap: track the app if needed, then route into its setup card — tracking must
    /// lead into setup, not just flip a checkmark (0031).
    ///
    /// The creation itself, and the `firstTargetAdded` event that goes with it,
    /// live in `MirrorCreation` since 0072 gave onboarding its own picker. Two
    /// screens creating targets is how one emitter of that event silently stops
    /// firing — which this codebase has already done once.
    private func open(_ row: Row) {
        // A row that already has a target re-tracks **that** one, whatever
        // made it. Keying this on "the name is not in the catalog" was wrong:
        // rows are grandfathered by scheme, so a pre-0059 custom app called
        // "Reddit" with its own scheme has a catalog name, fell through to
        // `track`, and — since `track` dedupes by scheme — got a second
        // "Reddit" inserted beside it while the user's own stayed untracked.
        if let t = row.target {
            // Read before retrack flips it: an untracked row being revived is
            // a mirror being created, not one being managed.
            let existed = t.isTracked
            MirrorCreation.retrack(t, in: ctx)
            // Decided at tap time, not render time: a mirror whose automation
            // has fired opens the manage sheet, everything else the setup
            // cover (0078 device feedback — reopening the instructions on a
            // working mirror read as "something is unfinished").
            if !AutomationVerification.setupPending(targetId: t.id) {
                manageTarget = t
            } else {
                setupShowsUntrack = existed
                setupTarget = t
            }
            return
        }
        guard let entry = SchemeRegistry.known.first(where: { $0.name == row.name }) else { return }
        setupShowsUntrack = false
        setupTarget = MirrorCreation.track(entry, in: ctx)
    }

    /// The one account of what untracking from either setup surface does —
    /// the cover and the manage sheet must not drift apart here.
    private func untrackFromSetup(_ target: Target) {
        target.isTracked = false
        target.endObserving()
        Target.pruneResidue(for: target.id)
        ctx.saveRecordingFailure()
    }

    /// Soft untrack — keeps the row + history, drops the app from the picker (and from
    /// the action's App-field suggestions).
    private func untrack(_ row: Row) {
        guard let t = row.target else { return }
        t.isTracked = false
        t.endObserving()
        Target.pruneResidue(for: t.id)
        ctx.saveRecordingFailure()
    }
}

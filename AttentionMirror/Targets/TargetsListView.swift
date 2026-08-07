import SwiftUI
import SwiftData

/// Home screen (0060 mockup): date line, greeting, the day's reach sentence,
/// a dot plot of when, and the "Your mirrors" card of tracked apps. Tap a row
/// to open its mirror; add or manage apps in Settings → "Apps you track" (the
/// home carries no + : adding an app is a rare setup act, not a top-level
/// action). The empty state still offers the way in, since a first-run user
/// has nothing else to go on. Untracked apps are hidden here but their data
/// is kept in the store (0016).
struct TargetsListView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase
    // Only tracked apps show here; untracking hides the row but keeps the Target +
    // its history (manage in Settings → Apps you track) (0016).
    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var targets: [Target]

    @State private var showingAdd = false
    @State private var showingSettings = false
    @State private var path = NavigationPath()
    // 0037 — the reflection's "See your … mirror" routes here.
    @State private var mirrorRouter = MirrorRouter.shared
    // 0060 — the reflection cover is presented at the app root, so its
    // dismissal is invisible to this view's own state. Watched here because
    // the reach it just logged belongs in today's numbers.
    @State private var reflectionRouter = ReflectionRouter.shared

    // 0035 — the observable pause source; the banner updates on its own when a pause
    // is armed anywhere (e.g. Settings) while this view is off-screen.
    @State private var pause = PauseState.shared
    @State private var showPauseSheet = false
    // 0064 — the app whose pause drawer is open, if any. Non-nil presents the
    // same PauseOptionsSheet with this app's wording.
    @State private var pausingApp: PauseRequest?

    /// One app's pause drawer request — the row that asked, carried to the sheet.
    private struct PauseRequest: Identifiable {
        let id: UUID
        let name: String
    }

    // 0045 — the wrapped weekly review: stored weeks and their router.
    @State private var reviewStore = ReviewStore.shared
    @State private var wrappedRouter = WrappedReviewRouter.shared

    // 0061 — the paid gate. Read, never enforced here: the enforcement is the
    // desk refusing a key, and a view that decided entitlement locally would be
    // a view that could be argued with.
    @State private var entitlement = EntitlementState.shared
    @State private var showPaywall = false

    /// Today's counted reaches, fetched manually (0060). NOT an `@Query`:
    /// the pushed MirrorView queries `Reach`, and a same-model `@Query` in
    /// parent and pushed child hangs the app — so the home reads the store
    /// by hand and refreshes on foreground and on navigation changes.
    @State private var todayReaches: [Reach] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if targets.isEmpty {
                    // No card to blend into here, so the banner just stacks above
                    // the empty state on the plain ground.
                    VStack(spacing: 0) {
                        if let until = pause.until {
                            pausedBanner(until: until)
                                .padding(.horizontal, Tokens.gutter)
                                .padding(.top, Tokens.Space.s)
                        }
                        emptyState
                    }
                } else {
                    home
                }
            }
            .background(Tokens.surface.ignoresSafeArea())
            .navigationTitle("")
            .inlineNavigationTitle()
            // One bar. The export moved to Settings → Privacy, which is where
            // its footer already said it lived; a bottom bar carrying a single
            // rare action was the last thing keeping a second toolbar on the
            // home screen.
            .toolbar {
                ToolbarItem(placement: .compatTopBarLeading) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                // 0067 — the global pause, moved out of the "Your mirrors"
                // header (Ananta). It sits on the NavigationStack root rather
                // than inside `home`, so it is reachable from the empty state
                // too, which previously had no way to pre-arm a pause at all.
                //
                // Liquid Glass comes from the toolbar itself on iOS 26, the same
                // as the gear opposite it; wrapping this in `GlassControl` would
                // put a second capsule inside the system's own. Below 26 both
                // buttons are plain bar items, which is the existing look.
                ToolbarItem(placement: .compatTopBarTrailing) {
                    Button { showPauseSheet = true } label: { Image(systemName: "zzz") }
                        .accessibilityLabel("Pause Attention Mirror")
                }
            }
            .sheet(isPresented: $showingAdd) {
                // Same screen as Settings → "Apps you track": toggle known apps or
                // add a custom one, so adding and managing are one consistent surface.
                // macOS (0034): the catalog of URL schemes is meaningless there —
                // pick from what's actually installed, keyed by bundle id.
                #if os(macOS)
                NavigationStack { MacAppPicker() }
                    .frame(minWidth: 440, minHeight: 480)
                #else
                NavigationStack { TrackedAppsView() }
                #endif
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .sheet(isPresented: $showPauseSheet) {
                PauseOptionsSheet { pause.pause($0) }
            }
            // 0064 — the same drawer, one app's scope. Presentable while globally
            // paused: "pause all for this meeting, Instagram until tomorrow" is a
            // real request, and the two scopes simply layer.
            .sheet(item: $pausingApp) { app in
                PauseOptionsSheet(app: app.name) { preset in
                    pause.pause(app: app.id, preset)
                }
            }
            // 0061 — the ask, only ever opened by a tap on the invitation.
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .navigationDestination(for: UUID.self) { mirrorDestination($0) }
            // 0045 — the wrapped review cover, presented from the home row.
            .compatFullScreenCover(item: $wrappedRouter.presented) { stored in
                NavigationStack {
                    WrappedReviewView(deck: .render(digest: stored.digest, review: stored.review),
                                      digest: stored.digest,
                                      startAt: wrappedRouter.startCard,
                                      writer: stored.writer) {   // 0053, DEBUG footer
                        wrappedRouter.dismiss()
                    }
                }
            }
            // Lazy expiry: an expired timed pause drops out when the app reactivates.
            // 0045 — the client runs the clock (0038): the first foreground after
            // Sunday 6pm generates the closed week's review.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    pause.refresh(appIds: targets.map(\.id))
                    refreshToday()
                    // 0050 — the foreground is still a wake source, and every
                    // foreground re-arms the pre-warm for the next close.
                    Task {
                        // 0053 — the resolver, not a default: the model writer
                        // when a usable desk key is cached, and nothing
                        // otherwise. 0056 — renew first (a no-op outside the
                        // window), and a week nobody can write is recorded as
                        // failed rather than quietly written by something else.
                        try? await ReviewWriterResolver.ensureProvisioned()
                        await WeeklyReviewCoordinator.generateIfDue(
                            ctx: ctx, writer: ReviewWriterResolver.current(),
                            source: .foreground)
                        // 0063 — report what settled. The foreground is the
                        // floor for generation and it is the floor for the
                        // receipt too: if iOS never grants a background wake,
                        // this is still how the desk hears.
                        await ReviewReceiptOutbox.flushOwed()
                        BackgroundReviewTask.arm()
                    }
                }
            }
            .task {
                refreshToday()
                // 0064 — seed the per-app pauses from the store: onChange(of:)
                // doesn't fire for the phase the app launches in, so without
                // this a pause armed in an earlier launch shows no mark until
                // the next foreground.
                pause.refresh(appIds: targets.map(\.id))
                // 0061 — ask StoreKit once per launch, so the home knows whether
                // to stand the invitation where a review would be.
                await entitlement.refresh()
                // 0053 — provision before resolving. `current()` reads a cached
                // key, so without this the first foreground after a close always
                // resolves to no writer and settles the week as failed.
                try? await ReviewWriterResolver.ensureProvisioned()
                await WeeklyReviewCoordinator.generateIfDue(
                    ctx: ctx, writer: ReviewWriterResolver.current(),
                    source: .foreground)
                await ReviewReceiptOutbox.flushOwed()
                BackgroundReviewTask.arm()
            }
        }
        // The reflection asked to land on an app's mirror: push it once the reflection
        // cover has dismissed and the home stack is back in view.
        .onChange(of: mirrorRouter.pendingTargetId) { _, id in
            guard let id else { return }
            path.append(id)
            mirrorRouter.clear()
        }
        // Popping back from a mirror after a manual reflection changes the
        // day's numbers: re-read on every stack transition (cheap — one day of
        // one fetch).
        .onChange(of: path.count) { _, _ in refreshToday() }
        // A dismissed reflection leaves a reach behind it. Foregrounding can
        // run before the intercept logs (the cover's .task fires after this
        // view's scenePhase handler), and closing with ✕ moves neither the
        // stack nor the scene phase — so without this the headline and the row
        // counts sit one reach short until something else happens to refresh.
        .onChange(of: reflectionRouter.pending == nil) { _, dismissed in
            if dismissed { refreshToday() }
        }
    }

    private func pausedBanner(until: Date) -> some View {
        PausedBanner(until: until) { pause.resume() }
    }

    // MARK: Today's numbers (0060)

    /// One fetch, filtered through the counting rule; everything on the home
    /// screen derives from this array.
    private func refreshToday() {
        let dayStart = Calendar.current.startOfDay(for: Date())
        let d = FetchDescriptor<Reach>(predicate: #Predicate { $0.at >= dayStart })
        todayReaches = MirrorStats.reaches((try? ctx.fetch(d)) ?? [])
    }

    /// Reaches for the apps on this screen. Web reaches live in their sites'
    /// mirrors; the home headline speaks about "your apps".
    private var appReaches: [Reach] {
        let tracked = Set(targets.map(\.id))
        return todayReaches.filter { r in r.target.map { tracked.contains($0.id) } ?? false }
    }

    private var countsByTarget: [UUID: Int] { MirrorStats.countByTarget(appReaches) }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning."
        case 12..<17: return "Good afternoon."
        default: return "Good evening."
        }
    }

    private var todayHeadline: String {
        let n = appReaches.count
        guard n > 0 else { return "You haven't reached for your apps today" }
        let times = n == 1 ? "once" : "\(n) times"
        return "You reached for your apps \(times) today"
    }

    // MARK: The home scroll (0060 mockup)

    private var home: some View {
        HomeScroll(
            pausedUntil: pause.until,
            onResume: { pause.resume() },
            greeting: greeting,
            headline: todayHeadline,
            hourly: appReaches.isEmpty ? nil : MirrorStats.byHour(appReaches),
            review: reviewStore.latest,
            onReview: { wrappedRouter.present($0) },
            // Only once we have actually looked (`isSubscribed` is nil until the
            // first refresh), so the ask does not flash at a subscriber on every
            // cold launch before StoreKit has answered.
            showInvite: entitlement.isSubscribed == false,
            onInvite: { showPaywall = true },
            onPauseApp: { pausingApp = .init(id: $0.id, name: $0.name) },
            onResumeApp: { pause.resume(app: $0) },
            rows: targets.map { .init(id: $0.id, name: $0.displayName,
                                      count: countLabel(for: $0),
                                      pausedUntil: pause.pausedUntil(app: $0.id),
                                      countValue: countsByTarget[$0.id] ?? 0) })
    }

    private func countLabel(for target: Target) -> String {
        let n = countsByTarget[target.id] ?? 0
        return "\(n) today"
    }

    @ViewBuilder
    private func mirrorDestination(_ id: UUID) -> some View {
        if let t = target(for: id) {
            MirrorView(target: t)
        } else {
            ContentUnavailableView("App not found", systemImage: "questionmark.circle")
        }
    }

    private func target(for id: UUID) -> Target? {
        if let t = targets.first(where: { $0.id == id }) { return t }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id }); d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private var emptyState: some View {
        // 0068 — the first frame a new user ever sees. It used to be a stock
        // ContentUnavailableView with a system-blue capsule, on the paper
        // ground: three design languages, and the very first tap landed on the
        // one that came free with the SDK.
        //
        // 0064's copy audit stands: "pause" now SILENCES the asking, so
        // inviting the user to "add the apps you want to pause" said the
        // opposite of what this screen means.
        EmptyState(title: "No apps yet",
                   message: "Add the apps you want to reflect on before opening.",
                   systemImage: "square.grid.2x2") {
            PrimaryAction("Add an App") { showingAdd = true }
        }
    }

}

/// The home screen's visual scroll (0060), split from TargetsListView so it
/// takes plain data and closures: the snapshot tests render its states
/// without SwiftData or the shared pause/review singletons.
struct HomeScroll: View {
    struct Row: Identifiable {
        let id: UUID
        let name: String
        let count: String
        /// 0064 — this app's own pause end, independent of the global one. The
        /// mark stays visible even while the global banner is up, so "Resume
        /// reflections" never silently promises this app back.
        var pausedUntil: Date? = nil
        /// The number inside `count`, for the numeric roll (0068).
        var countValue: Int?
    }

    var pausedUntil: Date?
    var onResume: () -> Void = {}
    /// Injectable so the snapshot goldens don't change with the calendar.
    var date: Date = .now
    let greeting: String
    let headline: String
    /// The figure inside `headline`, so it rolls instead of blinking (0068).
    var headlineValue: Int?
    /// nil hides the plot (a day with no reaches has no "when" to show).
    var hourly: [Int]?
    var review: StoredReview?
    var onReview: (StoredReview) -> Void = { _ in }
    /// 0061 — show the invitation in the review's place. True only when nobody
    /// has paid *and* no review exists: a lapsed subscriber keeps seeing the
    /// weeks they already have, because those are theirs.
    var showInvite: Bool = false
    var onInvite: () -> Void = {}
    /// 0064 — a row asked to be paused (the sheet is presented by the owner) or
    /// resumed. Separate from `onResume`, which is the global scope. (The global
    /// *pause* has no hook here any more: 0067 moved it to the toolbar, which
    /// the owner builds.)
    var onPauseApp: (Row) -> Void = { _ in }
    var onResumeApp: (UUID) -> Void = { _ in }
    let rows: [Row]

    var body: some View {
        ScrollView { content }
    }

    /// The scroll's inner stack, exposed so the snapshot tests can render it
    /// directly (a ScrollView lays out empty under ImageRenderer).
    var content: some View {
            VStack(alignment: .leading, spacing: 0) {
                // A pause is a standing state, not news: it leads the page.
                if let until = pausedUntil {
                    PausedBanner(until: until, onResume: onResume)
                        .padding(.top, Tokens.Space.s)
                }

                Text(date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.amLabel)
                    .foregroundStyle(Tokens.textSecondary)
                    .padding(.top, Tokens.Space.m)
                Text(greeting)
                    .font(.amDisplay)
                    .foregroundStyle(Tokens.textPrimary)
                    .padding(.top, Tokens.Space.xs)

                StatHeadline(headline, value: headlineValue)
                    .padding(.top, Tokens.Space.l)

                if let hourly {
                    DotPlot(hourly: hourly)
                        .padding(.top, Tokens.Space.l)
                }

                // 0067 — the global pause moved off this header and into the
                // toolbar (Ananta). It is a rare, screen-wide action, and a
                // second tappable word beside "Your mirrors" read as a label
                // for the list rather than a control over everything.
                SectionLabel("Your mirrors")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, Tokens.Space.xl)

                Card {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        NavigationLink(value: row.id) {
                            // A paused row says one word and nothing else
                            // (Ananta, 0067): the count and the zzz alongside
                            // "Paused" made the busiest state the noisiest. The
                            // still-counting promise lives in the pause sheet
                            // and the banner, both a tap away; the count itself
                            // is on the mirror this row opens.
                            AppRow(name: row.name,
                                   detail: row.pausedUntil == nil
                                       ? row.count
                                       : PausePhrase.pausedRowDetail,
                                   // nil while paused: the row says a word, not
                                   // a number, so there is no figure to roll.
                                   detailValue: row.pausedUntil == nil
                                       ? row.countValue : nil)
                        }
                        .buttonStyle(.pressable)
                        .contextMenu { rowMenu(row) }
                        if index < rows.count - 1 {
                            CardDivider(inset: Tokens.rowDividerInset)
                        }
                    }
                }
                .padding(.top, 12)

                // 0045 — the latest wrapped review, when one exists. It sits
                // below the mirrors (2026-08-04): the week is a thing to go
                // and read, not a thing to be told, and at the top it competed
                // with the day's own numbers for the first thing you see. A dot
                // still marks an unviewed week; it never nags beyond that.
                if let review {
                    Card {
                        Button { onReview(review) } label: {
                            WeeklyReviewRow(review: review)
                        }
                        .buttonStyle(.pressable)
                    }
                    .padding(.top, Tokens.Space.xl)
                } else if showInvite {
                    // 0061 — the same slot, the same shape, the empty state of
                    // that row. Without it the feature is invisible rather than
                    // unbought: the row renders only when a review exists, so a
                    // non-subscriber sees nothing here and is told nothing.
                    Card {
                        Button(action: onInvite) { WeeklyReviewInviteRow() }
                            .buttonStyle(.pressable)
                    }
                    .padding(.top, Tokens.Space.xl)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, Tokens.Space.l)
    }

    /// The row's long-press menu (0064): pause this one mirror, or resume it.
    /// Deliberately the only per-app control — the row is the mirror the pause
    /// acts on, and it is where the paused state shows.
    @ViewBuilder
    private func rowMenu(_ row: Row) -> some View {
        if let until = row.pausedUntil {
            Section("Paused \(PausePhrase.describe(until))") {
                Button { onResumeApp(row.id) } label: {
                    Label("Resume reflections", systemImage: "play.fill")
                }
            }
        } else {
            Button { onPauseApp(row) } label: {
                Label(PausePhrase.pauseAppMenuItem(row.name), systemImage: "zzz")
            }
        }
    }
}

/// The home row for the latest wrapped week (0045): archetype glyph, week
/// label, and an unviewed dot. Deliberately quiet — the loud part is inside.
private struct WeeklyReviewRow: View {
    let review: StoredReview

    var body: some View {
        HStack(spacing: Tokens.Space.m) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.title3)
                .frame(width: 30)
                .foregroundStyle(Tokens.textPrimary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your week, mirrored")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                // The label, not the key: under a cadence that closes more than
                // once a day the identity carries an hour, and "2026-08-01-08"
                // is a file name, not a sentence.
                Text("Week ending \(WeeklyReviewCoordinator.label(forKey: review.weekEnding))")
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
            Spacer()
            if review.viewedAt == nil {
                Circle().fill(.tint).frame(width: 9, height: 9)
                    .accessibilityLabel("New")
            }
            Image(systemName: "chevron.right")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textTertiary)
        }
        .padding(.horizontal, Tokens.Space.m)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }
}

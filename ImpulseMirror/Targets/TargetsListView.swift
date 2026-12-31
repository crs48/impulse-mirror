import SwiftUI
import SwiftData

/// Home screen (0060 mockup): date line, greeting, the day's reach sentence,
/// a dot plot of when, and the "Your mirrors" card of tracked apps. Tap a row
/// to open its mirror; the card's last row adds a new one (0088), and Settings
/// → "Add a Mirror" opens the same catalog. Untracked apps are hidden here but
/// their data is kept in the store (0016).
///
/// 0060 left the home without a `+` — "adding an app is a rare setup act, not
/// a top-level action" — and relied on the empty state to carry the
/// invitation. That held until 0072 shipped onboarding with no Skip and a
/// picker that creates a `Target` mid-flow: every user now reaches this screen
/// with a mirror already made, so the empty state is reachable only by
/// removing every one you have, and onboarding's closing "you can add more
/// anytime" was answered nowhere here. 0088 puts the way in at the bottom of
/// the card it extends rather than in the toolbar, which is still reserved for
/// acts on the whole screen (the pause) or the whole app (settings).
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
    // 0088 review — inserts `KeyboardPrewarm` into the real view hierarchy
    // once, from the same idle window as `CatalogPrewarm`. A plain Bool, not
    // reused across launches: this is about the keyboard subsystem's
    // process-wide one-time cost, so once per process is the whole job.
    @State private var shouldWarmKeyboard = false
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

    // 0094 — for the one-time card about an app that opened with no question.
    @State private var cooldown = ScreenCooldownState.shared
    @State private var notifications = NotificationState.shared

    /// One app's pause drawer request — the row that asked, carried to the sheet.
    private struct PauseRequest: Identifiable {
        let id: UUID
        let name: String
    }

    // 0045 — the wrapped weekly review: stored weeks and their router.
    @State private var reviewStore = ReviewStore.shared
    @State private var wrappedRouter = WrappedReviewRouter.shared

    /// The swipeable window's counted reaches, aggregated per day and fetched
    /// manually (0060, widened to fourteen days by 0073). NOT an `@Query`: the
    /// pushed MirrorView queries `Reach`, and a same-model `@Query` in parent
    /// and pushed child hangs the app — so the home reads the store by hand
    /// and refreshes on foreground and on navigation changes.
    ///
    /// One fetch for the whole window rather than one per page: fourteen days
    /// of one user's reaches is a few hundred rows, and the alternative (fetch
    /// on demand from the pager's page builder) would mean mutating state from
    /// inside `body`, which SwiftUI does not forgive.
    @State private var daySnapshots: [Date: DaySnapshot] = [:]
    /// The day of the first reach ever recorded, so the pager stops where the
    /// history does instead of offering empty days the app never saw.
    @State private var earliestReach: Date?
    /// The day on screen. `nil` until the first refresh seeds it with today.
    @State private var selectedDay: Date?
    /// Which day was "today" when the window was last built. Compared against
    /// `selectedDay` so a rollover can tell "they are standing on today" from
    /// "they swiped to this date", which are the same `Date` for one midnight.
    @State private var todayAtLastRefresh: Date?
    /// Has the home drawn its real numbers once? Until it has, the counts
    /// must not ROLL when they change (2026-09-08).
    ///
    /// The roll is for the user moving between two days: it says "this number
    /// became that number". The first population says nothing of the kind —
    /// there was no previous day and no previous number, only an empty
    /// snapshot the view drew for a frame because the store had not been read
    /// yet. Rolling it animates a change nobody made, and it does so during
    /// the launch, which is the one moment the app is too busy to finish an
    /// animation promptly: `.numericText()` mid-flight claims width from the
    /// app name beside it, and a launch that stalls leaves that on screen.
    ///
    /// Flipped a turn AFTER the first refresh rather than at the end of it,
    /// so the population that turns it on is itself never animated.
    @State private var countsAreLive = false
    /// Did the user actually leave? `.background`, the same test `AppLock` uses
    /// for relocking — not `.inactive`, which a notification-shade peek or the
    /// app switcher also produces without anybody going anywhere.
    @State private var leftTheApp = false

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
            #if canImport(UIKit)
            // 0088 review — must live in the real window hierarchy, not a
            // detached one, to actually warm the OS's keyboard subsystem.
            // Zero size, hidden, non-interactive: nothing about this is
            // visible or touchable, so its presence changes nothing on
            // screen while it does its job.
            .background {
                if shouldWarmKeyboard {
                    KeyboardPrewarm().frame(width: 0, height: 0)
                }
            }
            #endif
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
                        .accessibilityLabel("Pause all reflections")
                }
                // 0073 — the way back from a swipe. Thirteen days back should
                // not cost thirteen swipes forward. Absent on today, which is
                // where the user is almost always, so the bar stays two
                // controls wide in the ordinary case.
                if !targets.isEmpty && !isToday {
                    ToolbarItem(placement: .compatTopBarTrailing) {
                        Button("Today") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                selectedDay = Calendar.current.startOfDay(for: Date())
                            }
                        }
                    }
                }
            }
            // 0078 review — the same stand-down as TrackedAppsView: an
            // intent-driven reflection presents at the root, and any sheet
            // this view holds open blocks that presentation. A reflection
            // outranks whatever housekeeping was underway.
            .onChange(of: reflectionRouter.pending) { _, pending in
                guard let pending, !pending.startsInApp else { return }
                showingAdd = false
                showingSettings = false
                showPauseSheet = false
                pausingApp = nil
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
                // 0088 — from the home, finishing the setup walk should land
                // back on the home. Settings keeps the default: it pushes the
                // catalog, so the catalog is the destination there.
                NavigationStack { TrackedAppsView(dismissesAfterSetup: true) }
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
            .navigationDestination(for: UUID.self) { mirrorDestination($0) }
            .navigationDestination(for: FreshMirror.self) { mirrorDestination($0.id) }
            .navigationDestination(for: OverviewPlace.self) { OverviewView($0) }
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
            // 0094 — where the card about a quiet open leads.
            .navigationDestination(for: CooldownRoute.self) { _ in CooldownView() }
            // Lazy expiry: an expired timed pause drops out when the app reactivates.
            // 0045 — the client runs the clock (0038): the first foreground after
            // Sunday 6pm generates the closed week's review.
            .onChange(of: scenePhase) { _, phase in
                #if os(macOS)
                if phase != .active { leftTheApp = true }
                #else
                if phase == .background { leftTheApp = true }
                #endif
                if phase == .active {
                    pause.refresh(appIds: targets.map(\.id))
                    // 0073 — coming back from outside the app lands on today.
                    // The day axis is session state: it survives navigation
                    // inside the app, not re-entry into it. A home still parked
                    // on August 10 the next morning would show three reaches
                    // where there had been forty, which does not read as "you
                    // are looking at the past" so much as "these numbers are
                    // wrong".
                    let returning = leftTheApp
                    leftTheApp = false
                    refreshDays(resetToToday: returning)
                    cooldown.refresh(appIds: targets.map(\.id))   // 0094
                    // 0050 — the foreground is still a wake source, and every
                    // foreground re-arms the pre-warm for the next close.
                    // 0075 — the shared sequence, gate included: a locked
                    // device runs none of it (and calls no server).
                    Task {
                        await WeeklyReviewWake.run(ctx: ctx, source: .foreground)
                    }
                }
            }
            .task {
                refreshDays()
                // 0064 — seed the per-app pauses from the store: onChange(of:)
                // doesn't fire for the phase the app launches in, so without
                // this a pause armed in an earlier launch shows no mark until
                // the next foreground.
                pause.refresh(appIds: targets.map(\.id))
                cooldown.refresh(appIds: targets.map(\.id))
                // 0075 — the shared sequence (provision → generate → receipt →
                // arm), behind the gate: a locked device runs none of it.
                await WeeklyReviewWake.run(ctx: ctx, source: .foreground)
            }
            // 0088 — a second, independent `.task`, not appended to the one
            // above: that one already awaits the weekly review network wake,
            // which can run for seconds, and this must not queue behind it.
            // Delayed so it does not compete with the home's own first frame
            // for the CPU; `CatalogPrewarm` is a one-shot, so a slow launch
            // that cancels this before it fires just tries again next time
            // the home appears.
            //
            // Review pass — guarded against the fast-tap collision: without
            // this, someone opening "Add a mirror" within that first second
            // has the hidden warm-up land its own layout pass on the main
            // thread at the same moment as the real screen's, doubling
            // contention on exactly the screen this exists to keep smooth.
            // A genuine presentation warms the type on its own regardless, so
            // skipping here costs nothing. Same reasoning covers
            // `shouldWarmKeyboard`: a search field genuinely in use should
            // not have its focus contested by a hidden one warming up. Nor
            // should the question's, which is up within that second when an
            // automation launched the app, and which any tap now types in (0094).
            .task {
                try? await Task.sleep(for: .seconds(1))
                guard !showingAdd, !showingSettings,
                      ReflectionRouter.shared.pending == nil else { return }
                CatalogPrewarm.run()
                #if canImport(UIKit)
                shouldWarmKeyboard = true
                #endif
            }
        }
        // The reflection asked to land on an app's mirror: push it once the reflection
        // cover has dismissed and the home stack is back in view.
        .onChange(of: mirrorRouter.pendingTargetId) { _, id in
            guard let id else { return }
            showMirror(id)
        }
        // And once on arrival: a "See your mirror" tapped while onboarding
        // still owned the root sets the id BEFORE this view exists, and
        // `onChange` never fires for a value that was already there
        // (Ananta, 2026-08-24 — the tap landed on the guide instead).
        .onAppear {
            if let id = mirrorRouter.pendingTargetId { showMirror(id) }
        }
        // Popping back from a mirror after a manual reflection changes the
        // day's numbers: re-read on every stack transition (cheap — one day of
        // one fetch).
        .onChange(of: path.count) { _, _ in refreshDays() }
        // A dismissed reflection leaves a reach behind it. Foregrounding can
        // run before the intercept logs (the cover's .task fires after this
        // view's scenePhase handler), and Skip or Done moves neither the
        // stack nor the scene phase — so without this the headline and the row
        // counts sit one reach short until something else happens to refresh.
        // A reflection means they just reached for something, which is a fact
        // about today, so the home they come back to is today's (0073) — not
        // whatever past page happened to be open behind the cover.
        .onChange(of: reflectionRouter.pending == nil) { _, dismissed in
            if dismissed { refreshDays(resetToToday: true) }
        }
        // The tracked set is applied when the window is fetched, not when the
        // rows are drawn (it used to be the other way round), so a change to it
        // has to re-aggregate. Untracking is the case that shows: the row goes
        // away with the @Query, but its reaches stay in the cached totals, so
        // the headline keeps counting an app that is no longer on the screen.
        // Re-tracking an app that still has history from an earlier stretch is
        // the same bug in reverse.
        .onChange(of: targets.map(\.id)) { _, _ in refreshDays() }
        #if os(iOS)
        // 0094: any page pushed onto this stack counts, by depth, not by name.
        .asksForAppStoreReview(pagesOpen: path.count)
        #endif
    }

    /// The mirror the reflection asked for, straight above the home. It replaces
    /// the stack rather than adding to it (0094): a reflection started from a
    /// mirror's own page asks for the page already showing, and a second copy of
    /// it would put two live queries on one model, which hangs this app.
    private func showMirror(_ id: UUID) {
        path = NavigationPath([FreshMirror(id: id)])
        mirrorRouter.clear()
    }

    /// A mirror's page that is never the one already there. That one may have
    /// its entries or its setup open above it, and this path knows nothing of
    /// those: given the same id once more, it would change nothing.
    private struct FreshMirror: Hashable {
        let id: UUID
        private let page = UUID()
        init(id: UUID) { self.id = id }
    }

    private func pausedBanner(until: Date) -> some View {
        PausedBanner(until: until) { pause.resume() }
    }

    // MARK: The day window (0060, widened by 0073)

    /// The days the strip can page between: fourteen back from today, floored
    /// at the first reach ever recorded.
    private var days: [Date] { DayWindow.days(earliest: earliestReach) }

    /// The day on screen, which is today until the user swipes.
    private var day: Date { selectedDay ?? Calendar.current.startOfDay(for: Date()) }

    private var isToday: Bool { DayPhrase.isToday(day) }

    /// One fetch over the whole window, filtered through the counting rule and
    /// aggregated per day; everything on the home screen derives from it.
    ///
    /// Web reaches carry no `target` and fall out here: they live in their
    /// sites' mirrors, and the home speaks about "your apps".
    /// - Parameter resetToToday: true when the user is *arriving* rather than
    ///   moving around inside the app. Popping back from a mirror keeps the day
    ///   they were reading (they went in from that page to see more of it);
    ///   returning from the background, or from a reflection, does not.
    private func refreshDays(resetToToday: Bool = false) {
        let cal = Calendar.current
        earliestReach = firstReachDay()
        let window = DayWindow.days(earliest: earliestReach)
        guard let start = window.first,
              let end = cal.date(byAdding: .day, value: 1, to: window.last ?? start)
        else { return }

        let d = FetchDescriptor<Reach>(predicate: #Predicate { $0.at >= start && $0.at < end })
        let counted = MirrorStats.reaches((try? ctx.fetch(d)) ?? [])
        let tracked = Set(targets.map(\.id))
        let mine = counted.filter { r in r.target.map { tracked.contains($0.id) } ?? false }
        let removed = counted.filter { r in r.target.map { !tracked.contains($0.id) } ?? false }

        // Sliced by the same tested function the day axis is specified in
        // (`MirrorStats.onDay`), rather than a second grouping written inline
        // that could drift from it. Fourteen passes over a few hundred rows.
        daySnapshots = window.reduce(into: [:]) { out, day in
            let reaches = MirrorStats.onDay(mine, day, calendar: cal)
            out[day] = DaySnapshot(day: day,
                                   hourly: MirrorStats.byHour(reaches),
                                   countsByTarget: MirrorStats.countByTarget(reaches),
                                   omitsRemovedApps: !MirrorStats.onDay(removed, day, calendar: cal).isEmpty)
        }

        // Seeding, and the midnight rollover, in one tested rule (`DayWindow.
        // selection`) rather than a condition written inline here — the first
        // attempt at it lived in this method, was wrong at midnight, and no
        // test could see it.
        // A reset arrives as "nothing is selected", which the rule already
        // answers with today — no second code path to keep in step with it.
        selectedDay = DayWindow.selection(current: resetToToday ? nil : selectedDay,
                                          previousToday: todayAtLastRefresh,
                                          window: window)
        todayAtLastRefresh = window.last

        // Next turn, not this one: the write above is the first population,
        // and it must land unanimated. Everything after it is a day change,
        // which is what the roll is for.
        if !countsAreLive {
            Task { @MainActor in countsAreLive = true }
        }
    }

    /// The day of the oldest reach in the store, or nil when there are none.
    private func firstReachDay() -> Date? {
        var d = FetchDescriptor<Reach>(sortBy: [SortDescriptor(\.at, order: .forward)])
        d.fetchLimit = 1
        return (try? ctx.fetch(d))?.first.map { Calendar.current.startOfDay(for: $0.at) }
    }

    private func snapshot(for day: Date) -> DaySnapshot {
        daySnapshots[Calendar.current.startOfDay(for: day)] ?? .empty(day)
    }

    private var countsByTarget: [UUID: Int] { snapshot(for: day).countsByTarget }

    /// Time of day, not the day on screen — which is exactly why the strip
    /// shows it on today alone.
    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning."
        case 12..<17: return "Good afternoon."
        default: return "Good evening."
        }
    }

    /// The one-time explanation (0094).
    private var cooldownCard: CooldownCard? {
        guard let app = cooldown.toExplain(among: targets) else { return nil }
        return CooldownCard(
            app: app.displayName,
            length: cooldown.length(for: app.id),
            notifies: cooldown.notifies,
            asked: notifications.asked,
            onNotify: {
                #if os(iOS)
                notifications.turnOn()
                #endif
            },
            onChange: {
                cooldown.markExplained()
                path.append(CooldownRoute())
            },
            onDismiss: { withAnimation(Motion.response) { cooldown.markExplained() } })
    }

    // MARK: The home scroll (0060 mockup)

    private var home: some View {
        let onlyApps = !targets.contains(where: \.isCustom)
        return HomeScroll(
            pausedUntil: pause.until,
            onResume: { pause.resume() },
            greeting: greeting,
            days: days,
            cooldownCard: cooldownCard,
            // Nil writes are dropped. `scrollPosition(id:)` sets its binding to
            // nil whenever the scroll is not settled on a page, and `day` reads
            // through to today when it is nil — so a half-finished drag from a
            // past day would flip the row counts to today's numbers and blink
            // the "Today" button out of the toolbar. The last settled day stays
            // the day of record until another one settles.
            selectedDay: Binding(get: { selectedDay },
                                 set: { if let new = $0 { selectedDay = new } }),
            page: { day in
                let snap = snapshot(for: day)
                return DayPage(headline: DayPhrase.headline(count: snap.total, day: day,
                                                            onlyApps: onlyApps),
                               hourly: snap.hourly)
            },
            review: reviewStore.latest,
            onReview: { wrappedRouter.present($0) },
            onPauseApp: { pausingApp = .init(id: $0.id, name: $0.name) },
            onResumeApp: { pause.resume(app: $0) },
            onReachByHand: { ByHandReach.begin(targetId: $0) },
            onAdd: { showingAdd = true },
            onOverview: { path.append(OverviewPlace()) },
            onOpenDay: { path.append(OverviewPlace(opening: snapshot(for: $0), mirrors: targets.map(\.id))) },
            rollsCounts: countsAreLive,
            onlyApps: onlyApps,
            rows: targets.map { .init(id: $0.id, name: $0.displayName,
                                      count: countLabel(for: $0),
                                      needsSetup: rowNeedsSetup($0),
                                      pausedUntil: pause.pausedUntil(app: $0.id),
                                      reachesByHand: $0.isCustom,
                                      canPause: !AutomationVerification.isByHandOnly($0)) })
    }

    /// "14 today" on today, bare "14" on any other day (0073): the day is
    /// named directly above this card, and a row that restated it on every
    /// line would say it four times over.
    private func countLabel(for target: Target) -> String {
        DayPhrase.rowDetail(count: countsByTarget[target.id] ?? 0, day: day)
    }

    /// The dashed-circle glyph instead of the day's count (Ananta,
    /// 2026-08-24, twice revised): only when the walk is genuinely pending
    /// AND this page has nothing to count — a re-added mirror keeps its
    /// history, and a real count is always the better answer than a setup
    /// nudge (the review's finding 8: the row claimed "Set up" over fourteen
    /// recorded reaches). Platform truth lives in `setupPending`: the Mac
    /// builds no automation and never shows the glyph.
    private func rowNeedsSetup(_ target: Target) -> Bool {
        (countsByTarget[target.id] ?? 0) == 0
            && AutomationVerification.setupPending(for: target)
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
        ContentUnavailableView {
            Label("No apps yet", systemImage: "square.grid.2x2")
        } description: {
            // 0064 copy audit: "pause" is now a feature that SILENCES the
            // asking, so inviting the user to "add the apps you want to pause"
            // said the opposite of what this screen means.
            Text("Add the apps you want to reflect on before opening.")
        } actions: {
            // 0088 — the same words as the card's row and the Settings
            // door. "App" predates the 2026-08-04 rename to "Add a Mirror",
            // and the section above this card is called "Your mirrors".
            Button("Add a mirror") { showingAdd = true }
                .buttonStyle(.borderedProminent)
            // 0094 — a removed mirror keeps its history, and the Overview is the
            // one page left that shows it.
            if earliestReach != nil {
                Button("See your overview") { path.append(OverviewPlace()) }
            }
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
        /// 0078 — the walk is pending and this page has nothing to count;
        /// the row shows the dashed-circle glyph instead of the count.
        var needsSetup: Bool = false
        /// 0064 — this app's own pause end, independent of the global one. The
        /// mark stays visible even while the global banner is up, so "Resume
        /// reflections" never silently promises this app back.
        var pausedUntil: Date? = nil
        /// 0094 — a mirror the person named themself, so its menu offers the
        /// reach it cannot always see for itself.
        var reachesByHand = false
        /// 0094 — false while nothing but a tap ever starts it: there is no
        /// asking to pause.
        var canPause = true
    }

    var pausedUntil: Date?
    var onResume: () -> Void = {}
    /// Injectable so the snapshot goldens don't change with the calendar.
    var date: Date = .now
    let greeting: String
    /// 0073 — the swipeable days, oldest first and today last. Empty means
    /// "just `date`'s day", which is what a store with nothing in it gets.
    var days: [Date] = []
    /// 0094 — the once-ever card about an app that opened with no question.
    /// Defaulted so the snapshot goldens construct `HomeScroll` unchanged.
    var cooldownCard: CooldownCard? = nil
    var selectedDay: Binding<Date?> = .constant(nil)
    /// One day's sentence and shape, asked for lazily: the pager only builds
    /// the page it is showing and its neighbours.
    var page: (Date) -> DayPage = { _ in .blank }
    /// Passed to `DayStrip.scrolls`; see the note there. Only the snapshot
    /// tests ever turn it off.
    var pagesDays = true
    var review: StoredReview?
    var onReview: (StoredReview) -> Void = { _ in }
    /// 0064 — a row asked to be paused (the sheet is presented by the owner) or
    /// resumed. Separate from `onResume`, which is the global scope. (The global
    /// *pause* has no hook here any more: 0067 moved it to the toolbar, which
    /// the owner builds.)
    var onPauseApp: (Row) -> Void = { _ in }
    var onResumeApp: (UUID) -> Void = { _ in }
    /// 0094 — "I'm reaching for it", from the row's menu.
    var onReachByHand: (UUID) -> Void = { _ in }
    /// 0088 — the card's terminal "Add a mirror" row. Defaulted so the
    /// snapshot goldens construct `HomeScroll` unchanged.
    var onAdd: () -> Void = {}
    /// 0094 — the Overview, from its own card and from a day's plot.
    var onOverview: () -> Void = {}
    var onOpenDay: ((Date) -> Void)?
    /// Do the row counts roll as they change? False through the launch, until
    /// the owner has real numbers on screen — see `TargetsListView
    /// .countsAreLive`. Defaulted off so the goldens, which render one fixed
    /// day, construct this unchanged.
    var rollsCounts = false
    /// 0094 — false with a mirror among them that the person named themself,
    /// which may be a book: then these are mirrors, not apps.
    var onlyApps = true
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

                if let cooldownCard {
                    cooldownCard.padding(.top, Tokens.Space.s)
                }

                // 0073 — the day axis. The date line, the greeting, the
                // sentence and the plot all live inside it now, because all
                // four are about one day and this is the thing that changes
                // which day that is. Everything below stays put.
                DayStrip(days: days.isEmpty ? [Calendar.current.startOfDay(for: date)] : days,
                         selected: selectedDay,
                         now: date,
                         greeting: greeting,
                         page: page,
                         scrolls: pagesDays,
                         onOpenDay: onOpenDay)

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
                            // 0073's count roll lives INSIDE AppRow now, on
                            // the detail text alone: `.numericText()` on the
                            // whole row glyph-rolled the app names too the
                            // moment any load-time animation ran (Ananta,
                            // 2026-08-24 — "like a poltergeist").
                            AppRow(name: row.name,
                                   detail: detail(for: row),
                                   detailSymbol: showsSetupGlyph(row) ? "exclamationmark.circle" : nil,
                                   detailSymbolLabel: "Needs setting up",
                                   // 0073's count roll, asked for by the one
                                   // screen it is about, and only once this
                                   // screen has numbers to roll BETWEEN (see
                                   // `AppRow.rollsDetail`, `countsAreLive`).
                                   rollsDetail: rollsCounts)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { rowMenu(row) }
                        // 0088 — unconditional now. The add row always
                        // follows, so the last mirror is no longer the last
                        // thing in the card and the `index < count - 1` guard
                        // it needed goes with it.
                        CardDivider(inset: Tokens.rowDividerInset)
                    }
                    // 0088 — the way to a second mirror, in the group it
                    // extends. Shown on past pages too, unlike "Paused": that
                    // is a claim about now (0073) and this is a standing
                    // capability, and a control that vanishes when you swipe
                    // back is worse than one that is briefly beside the point.
                    AddMirrorRow(action: onAdd)
                }
                .padding(.top, 12)
                // The transaction the counts roll in lives on the count
                // itself now (`AppRow`), not here on the card (2026-09-08).
                // It was here to give `.contentTransition` something to run
                // in, since a swipe writes the day through a scroll binding
                // outside any animation — but an implicit animation animates
                // EVERY layout change in the subtree it wraps, and the
                // subtree here was the whole card. One `.animation` on the
                // one text that is meant to move does the same job and can
                // reach nothing else.

                // 0094 — every mirror at once, over any stretch of time. Its own
                // card rather than a row above: those are apps, and this is not.
                Card {
                    Button(action: onOverview) {
                        DoorRow(symbol: "chart.bar", title: "Overview",
                                caption: "All your \(onlyApps ? "apps" : "mirrors"), by day, week, month or year")
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, Tokens.Space.xl)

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
                        .buttonStyle(.plain)
                    }
                    .padding(.top, Tokens.Space.xl)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, Tokens.Space.l)
    }

    /// What a row says on its trailing edge.
    ///
    /// "Paused" is a statement about **now**, so it belongs to today's page and
    /// nowhere else (0073). On a past page it would answer a different question
    /// than the rows beside it, and it would hide the one number that page
    /// exists to show: swipe to last Tuesday with an app paused and its Tuesday
    /// count would be unreachable from the home.
    /// The dashed circle yields to "Paused" (a statement about now beats a
    /// standing nudge) and never shows alongside a count.
    private func showsSetupGlyph(_ row: Row) -> Bool {
        row.needsSetup && !(row.pausedUntil != nil && showsToday)
    }

    private func detail(for row: Row) -> String {
        guard row.pausedUntil != nil, showsToday else { return row.count }
        // A paused row says one word and nothing else (Ananta, 0067): the count
        // and the zzz alongside "Paused" made the busiest state the noisiest.
        // The still-counting promise lives in the pause sheet and the banner.
        return PausePhrase.pausedRowDetail
    }

    /// Is the strip showing today? Nil means nothing has settled yet, which is
    /// only true before the first refresh, and today is what that shows.
    private var showsToday: Bool {
        guard let day = selectedDay.wrappedValue else { return true }
        return Calendar.current.isDate(day, inSameDayAs: date)
    }

    /// The row's long-press menu: pause this one mirror, or resume it (0064).
    /// The row is the mirror the pause acts on, and it is where the paused state
    /// shows. A mirror of the person's own gets the reach first (0094), so that
    /// saying "I'm about to" does not take a trip through its page.
    @ViewBuilder
    private func rowMenu(_ row: Row) -> some View {
        if row.reachesByHand {
            Button { onReachByHand(row.id) } label: {
                Label(CustomMirrorCopy.reachMenuItem(row.name), systemImage: "hand.tap")
            }
        }
        if let until = row.pausedUntil {
            Section("Paused \(PausePhrase.describe(until))") {
                Button { onResumeApp(row.id) } label: {
                    Label("Resume reflections", systemImage: "play.fill")
                }
            }
        } else if row.canPause {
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
        // The label, not the key: under a cadence that closes more than once a
        // day the identity carries an hour, and "2026-08-01-08" is a file name,
        // not a sentence.
        DoorRow(symbol: "sparkles.rectangle.stack", title: "Your week, mirrored",
                caption: "Week ending \(WeeklyReviewCoordinator.label(forKey: review.weekEnding))",
                isNew: review.viewedAt == nil)
    }
}

/// A home row that opens a screen which is not one app's mirror: a glyph, a
/// name, and a line about what is behind it.
private struct DoorRow: View {
    let symbol: String
    let title: String
    let caption: String
    /// The unviewed dot.
    var isNew = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Tokens.Space.m) {
            // At the accessibility sizes the words need its room as well: beside
            // it, "Overview" was broken into three lines.
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .font(.title3)
                    // At least, not exactly: the glyph grows with the text.
                    .frame(minWidth: 30)
                    .foregroundStyle(Tokens.textPrimary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                Text(caption)
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
            Spacer()
            if isNew {
                Circle().fill(.tint).frame(width: 9, height: 9)
                    .accessibilityLabel("New")
            }
            Image(systemName: "chevron.right")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textTertiary)
        }
        .padding(.horizontal, Tokens.Space.m)
        // Inside the minimum height until the text outgrows it, and then the
        // words still stop short of the card's edge.
        .padding(.vertical, Tokens.Space.s)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }
}

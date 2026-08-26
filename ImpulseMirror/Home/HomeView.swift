import SwiftUI
import SwiftData

/// The home (0082, 0083 WP9): a study dashboard or a browse surface —
/// nothing else, because the app IS the two-mode state machine now. Replaces
/// the multi-mirror home (0060/0073, superseded).
///
/// - **A live study** shows one card: awaiting setup, day N of 7 with
///   today's count, the closing door on day 8, or the quiet building line.
///   The pause control is collapsed into the study card (0082: one
///   study-scoped pause; global and per-app scopes stopped being separate
///   ideas when only one app can intercept).
/// - **No live study** is browse mode: the study-complete card when a report
///   just landed, the report archive, the sample report, and the doors into
///   WP8's funnel. Nothing logs here — the seams enforce that
///   (`StudyStore.seamAdmits`); this screen is just its face.
///
/// Reads the store by hand and refreshes on foreground, task, and
/// presentation changes (the old home's hard-won discipline: a live `@Query`
/// here plus one in a pushed child hangs navigation, 0037/0060).
struct HomeView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase

    // MARK: Derived state (plain data; see `refresh()`)

    @State private var mode: HomeMode = .browse
    @State private var liveStudy: StudySummary?
    @State private var reachesToday = 0
    @State private var hourlyToday: [Int] = Array(repeating: 0, count: 24)
    @State private var completeStudy: StudySummary?
    @State private var archive: [StudySummary] = []

    // MARK: Presentation

    @State private var showingSettings = false
    @State private var showingClosing = false
    @State private var presentedReport: StoredStudyReport?
    @State private var reportRouter = StudyReportRouter.shared
    @State private var journalTarget: Target?
    @State private var showPauseSheet = false

    // MARK: Shared observables

    @State private var pause = PauseState.shared
    @State private var reflectionRouter = ReflectionRouter.shared
    // 0037's "See your mirror" router: the reflection's exit still points
    // here, and the home IS the mirror now — consume the request, land on
    // the dashboard the reach already updated.
    @State private var mirrorRouter = MirrorRouter.shared
    @State private var entitlement = EntitlementState.shared
    @State private var reports = StudyReportStore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(.horizontal, Tokens.gutter)
                    .padding(.bottom, Tokens.Space.l)
            }
            .background(Tokens.surface.ignoresSafeArea())
            .navigationTitle("")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .compatTopBarLeading) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            // 0084 — the stand-down: an intent-driven reflection presents at
            // the app root, and any sheet or cover this view holds open
            // blocks that presentation. A reflection outranks housekeeping;
            // the closing draft is already on disk, so dismissing the flow
            // loses nothing.
            .onChange(of: reflectionRouter.pending) { _, pending in
                guard pending != nil,
                      pending?.surface != Surface.manual.rawValue else { return }
                showingSettings = false
                showPauseSheet = false
                showingClosing = false
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .sheet(isPresented: $showPauseSheet) {
                // The study-scoped pause: one drawer, named for the studied
                // app, arming the global pause — with one app under study
                // the two scopes are the same silence (0082).
                PauseOptionsSheet(app: liveStudy?.appName) { pause.pause($0) }
            }
            .compatFullScreenCover(isPresented: $showingClosing) {
                if let study = liveStudy {
                    ClosingHostView(studyId: study.id) {
                        refresh()
                        // The report should not wait for the next foreground:
                        // run the one wake sequence now (provision → generate
                        // → receipt → arm; ProBeta-gated inside).
                        Task { await WeeklyReviewWake.run(ctx: ctx, source: .foreground) }
                    }
                }
            }
            // isPresented-style destinations rather than item-style:
            // `navigationDestination(item:)` wants Hashable, and neither a
            // report document nor a model row should grow hashing for a push.
            .navigationDestination(isPresented: Binding(
                get: { presentedReport != nil },
                set: { if !$0 { presentedReport = nil } })) {
                if let presentedReport {
                    LockedReportView(document: presentedReport.report)
                        .inlineNavigationTitle()
                        .onAppear { StudyReportStore.shared.markViewed(presentedReport.studyId) }
                }
            }
            // The announce router's cover (Wave 3 integration): a tap on
            // "your report is ready" lands here — the old home's wrapped
            // cover role, taken over per StudyReportRouter's doc. Behind the
            // same AppLock gate as every real-report surface; marking viewed
            // waits for the report to actually be on screen.
            .compatFullScreenCover(isPresented: Binding(
                get: { reportRouter.presented != nil },
                set: { if !$0 { reportRouter.dismiss() } })) {
                if let routed = reportRouter.presented {
                    NavigationStack {
                        LockedReportView(document: routed.report)
                            .inlineNavigationTitle()
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Done") { reportRouter.dismiss() }
                                }
                            }
                            .onAppear { StudyReportStore.shared.markViewed(routed.studyId) }
                    }
                }
            }
            .navigationDestination(isPresented: Binding(
                get: { journalTarget != nil },
                set: { if !$0 { journalTarget = nil } })) {
                if let journalTarget {
                    JournalsListView(target: journalTarget)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    pause.refresh(appIds: liveStudy?.targetId.map { [$0] } ?? [])
                    refresh()
                    // 0050/0075 — every foreground is a wake source; the gate
                    // inside keeps a locked device from running the pipeline.
                    Task {
                        await WeeklyReviewWake.run(ctx: ctx, source: .foreground)
                        refresh()
                    }
                }
            }
            // A dismissed reflection leaves a reach behind it (the cover's
            // .task can log after this view's scenePhase handler ran).
            .onChange(of: reflectionRouter.pending == nil) { _, dismissed in
                if dismissed { refresh() }
            }
            .onChange(of: mirrorRouter.pendingTargetId) { _, id in
                guard id != nil else { return }
                mirrorRouter.clear()
                refresh()
            }
            .task {
                refresh()
                // A "See your mirror" tapped while onboarding still owned the
                // root sets the id BEFORE this view exists (0037/0084); the
                // dashboard is the mirror now, so arriving here answers it.
                if mirrorRouter.pendingTargetId != nil { mirrorRouter.clear() }
                pause.refresh(appIds: liveStudy?.targetId.map { [$0] } ?? [])
                // 0061/0075 — entitlement BEFORE the wake: `ProBeta.isActive`
                // reads this cache, and an entitled-but-never-coded device
                // must count as active by the time the gate is asked.
                await entitlement.refresh()
                await WeeklyReviewWake.run(ctx: ctx, source: .foreground)
                refresh()
            }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let completeStudy {
                StudyCompleteCard(appName: completeStudy.appName,
                                  onRead: { readReport(completeStudy) },
                                  onDismiss: { acknowledge(completeStudy) })
                    .padding(.top, Tokens.Space.s)
                    .padding(.bottom, Tokens.Space.m)
            }

            switch mode {
            case .browse:
                browse
            case .awaitingSetup(let app):
                studyCard(kicker: "STUDY PAID", app: app) {
                    Text(HomePhrase.setupLine(appName: app))
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    #if os(iOS)
                    PrimaryAction("Finish Setting Up") { HomeFunnelHooks.startStudy() }
                        .padding(.top, Tokens.Space.s)
                    #endif
                }
            case .running(let app, let day):
                dashboard(app: app, day: day)
            case .closingDue(let app):
                studyCard(kicker: "WEEK COMPLETE", app: app) {
                    Text(HomePhrase.closingLine(appName: app))
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    PrimaryAction("Answer the Closing Questions") { showingClosing = true }
                        .padding(.top, Tokens.Space.s)
                    journalRow(appName: app)
                }
            case .buildingReport(let app):
                studyCard(kicker: "BUILDING YOUR REPORT", app: app) {
                    Text(HomePhrase.buildingLine(appName: app))
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    journalRow(appName: app)
                }
            }
        }
    }

    // MARK: The active-study dashboard

    @ViewBuilder
    private func dashboard(app: String, day: Int) -> some View {
        kickerLine("\(HomePhrase.dayLabel(day).uppercased()) · \(app.uppercased())")
            .padding(.top, Tokens.Space.s)

        StatHeadline(HomePhrase.todayHeadline(count: reachesToday, appName: app))
            .padding(.top, Tokens.Space.m)

        if reachesToday > 0 {
            DotPlot(hourly: hourlyToday)
                .padding(.top, Tokens.Space.l)
        }

        Card {
            journalRowInner(appName: app)
            CardDivider(inset: Tokens.Space.m)
            pauseRow(appName: app)
        }
        .padding(.top, Tokens.Space.xl)

        if pause.until != nil {
            Text(PausePhrase.stillCountedNote(app: app))
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .padding(.top, Tokens.Space.s)
        }
    }

    /// The one-card states (setup, closing, building) share this frame.
    private func studyCard(kicker: String, app: String,
                           @ViewBuilder body: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            kickerLine("\(kicker) · \(app.uppercased())")
            body()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Tokens.Space.m)
        .background(
            RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                .fill(Tokens.surfaceRaised)
                .shadow(color: Tokens.cardShadow,
                        radius: Tokens.cardShadowRadius, y: Tokens.cardShadowY)
        )
        .padding(.top, Tokens.Space.s)
    }

    private func kickerLine(_ text: String) -> some View {
        Text(text)
            .font(.amCaption.weight(.bold))
            .kerning(1.4)
            .foregroundStyle(ReportPalette.accent)
            .accessibilityAddTraits(.isHeader)
    }

    /// The journal door, card-row form (inside the dashboard Card).
    private func journalRowInner(appName: String) -> some View {
        Button { openJournal() } label: {
            HStack(spacing: Tokens.Space.m) {
                Image(systemName: "text.book.closed")
                    .font(.title3)
                    .frame(width: 30)
                    .foregroundStyle(Tokens.textPrimary)
                Text("Your words this week")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.amCaption.weight(.semibold))
                    .foregroundStyle(Tokens.textTertiary)
            }
            .padding(.horizontal, Tokens.Space.m)
            .frame(minHeight: Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The journal door, free-standing form (the closing/building cards).
    private func journalRow(appName: String) -> some View {
        Button { openJournal() } label: {
            HStack(spacing: Tokens.Space.s) {
                Text("Your words this week")
                    .font(.amBody)
                Image(systemName: "chevron.right")
                    .font(.amCaption.weight(.semibold))
                    .foregroundStyle(Tokens.textTertiary)
            }
            .foregroundStyle(Tokens.textSecondary)
        }
        .buttonStyle(.plain)
        .padding(.top, Tokens.Space.s)
    }

    /// The study-scoped pause row (0082: pause collapsed into the study
    /// card). Paused resumes on one tap; unpaused opens the preset drawer.
    @ViewBuilder
    private func pauseRow(appName: String) -> some View {
        if let until = pause.until {
            Button { pause.resume() } label: {
                HStack(spacing: Tokens.Space.m) {
                    Image(systemName: "zzz")
                        .font(.title3)
                        .frame(width: 30)
                        .foregroundStyle(Tokens.textPrimary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Paused \(PausePhrase.describe(until))")
                            .font(.amBody)
                            .foregroundStyle(Tokens.textPrimary)
                        Text("Tap to resume reflections")
                            .font(.amCaption)
                            .foregroundStyle(Tokens.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Tokens.Space.m)
                .frame(minHeight: Tokens.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Button { showPauseSheet = true } label: {
                HStack(spacing: Tokens.Space.m) {
                    Image(systemName: "zzz")
                        .font(.title3)
                        .frame(width: 30)
                        .foregroundStyle(Tokens.textPrimary)
                    Text(PausePhrase.pauseAppMenuItem(appName))
                        .font(.amBody)
                        .foregroundStyle(Tokens.textPrimary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.amCaption.weight(.semibold))
                        .foregroundStyle(Tokens.textTertiary)
                }
                .padding(.horizontal, Tokens.Space.m)
                .frame(minHeight: Tokens.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: The browse home (0082: no logging, and the honest doors)

    @ViewBuilder
    private var browse: some View {
        if !archive.isEmpty {
            SectionLabel("Your reports")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Tokens.Space.l)
            Card {
                ForEach(Array(archive.enumerated()), id: \.element.id) { index, study in
                    Button { readReport(study, archiveFirst: false) } label: {
                        AppRow(name: study.appName,
                               detail: HomePhrase.archiveDetail(startsAt: study.startsAt))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { openJournal(targetId: study.targetId) } label: {
                            Label("View journal", systemImage: "text.book.closed")
                        }
                    }
                    if index < archive.count - 1 {
                        CardDivider(inset: Tokens.rowDividerInset)
                    }
                }
            }
            .padding(.top, 12)
        }

        SectionLabel("Explore")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Tokens.Space.xl)
        Card {
            NavigationLink { SampleReportView() } label: {
                exploreRow(symbol: "doc.text.magnifyingglass",
                           title: "See a sample report")
            }
            .buttonStyle(.plain)
            #if os(iOS)
            if let replay = HomeFunnelHooks.replayDemo {
                CardDivider(inset: Tokens.rowDividerInset)
                Button { replay() } label: {
                    exploreRow(symbol: "sparkles", title: "Try the mirror")
                }
                .buttonStyle(.plain)
            }
            #endif
        }
        .padding(.top, 12)

        #if os(iOS)
        // The quiet start-a-study card (0082's browse-mode decision). Behind
        // the Pro beta gate like the old home's invitation (0075): a locked
        // device sees no purchase surface anywhere. No prices here — price
        // strings come from StoreKit at the paywall, never copy.
        if ProBeta.shared.isActive {
            Card {
                Button { HomeFunnelHooks.startStudy() } label: {
                    VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                        HStack(spacing: Tokens.Space.s) {
                            Text(archive.isEmpty ? "Start a study" : "Start another study")
                                .font(.amBody.weight(.semibold))
                                .foregroundStyle(Tokens.textPrimary)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.amCaption.weight(.semibold))
                                .foregroundStyle(Tokens.textTertiary)
                        }
                        Text("One app, one week, one report. Nothing auto-renews.")
                            .font(.amCaption)
                            .foregroundStyle(Tokens.textSecondary)
                    }
                    .padding(Tokens.Space.m)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, Tokens.Space.xl)
        }
        #endif
    }

    private func exploreRow(symbol: String, title: String) -> some View {
        HStack(spacing: Tokens.Space.m) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 30)
                .foregroundStyle(Tokens.textPrimary)
            Text(title)
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textTertiary)
        }
        .padding(.horizontal, Tokens.Space.m)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }

    // MARK: - Acts

    /// Re-derive everything from the store. Cheap (a handful of fetches over
    /// small tables) and idempotent, so every trigger just calls it.
    private func refresh() {
        let store = StudyStore(context: ctx)
        // Day 7 crossed while the app was open: the store's own idempotent
        // close-out, the same call every wake makes.
        store.markClosingDueIfEnded()

        let live = store.activeStudy
        liveStudy = live.map(StudySummary.init)
        mode = HomeMode.derive(live: live)
        completeStudy = store.newestAwaitingReport.map(StudySummary.init)
        archive = store.archivedStudies.map(StudySummary.init)

        if case .running = mode, let targetId = live?.target?.id {
            let cal = Calendar.current
            let start = cal.startOfDay(for: Date())
            let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
            let d = FetchDescriptor<Reach>(predicate: #Predicate {
                $0.target?.id == targetId && $0.at >= start && $0.at < end
            })
            let counted = MirrorStats.reaches((try? ctx.fetch(d)) ?? [])
            reachesToday = counted.count
            hourlyToday = MirrorStats.byHour(counted)
        } else {
            reachesToday = 0
            hourlyToday = Array(repeating: 0, count: 24)
        }
    }

    /// Open a study's report. Reading it acknowledges the week: the study
    /// archives (reportReady → archived) so the complete card stands down —
    /// once per study, by the row's own state.
    private func readReport(_ study: StudySummary, archiveFirst: Bool = true) {
        guard let stored = reports.report(for: study.id) else {
            // The row said reportReady but the file is unreadable (transient
            // I/O, a downgrade). Skip-never-delete is the store's rule; the
            // honest surface here is no navigation and no archive.
            FailureLog.shared.record(.reviewFetchThrew, detail: "study report missing")
            return
        }
        reports.markViewed(study.id)
        if archiveFirst { acknowledge(study) }
        presentedReport = stored
    }

    /// The complete card's exit: archive the study (the card's once-only
    /// marker IS this state change); the report stays in the archive list.
    private func acknowledge(_ study: StudySummary) {
        let store = StudyStore(context: ctx)
        if let row = store.study(id: study.id) {
            try? store.archive(row)
        }
        refresh()
    }

    private func openJournal(targetId: UUID? = nil) {
        let id = targetId ?? liveStudy?.targetId
        guard let id else { return }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        guard let target = try? ctx.fetch(d).first else { return }
        journalTarget = target
    }
}

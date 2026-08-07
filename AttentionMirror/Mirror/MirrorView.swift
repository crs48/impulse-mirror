import SwiftUI
import SwiftData
import Charts

/// The mirror (0005): daily reach bars, the trigger-window line, and the user's own
/// words for this app. Data-first, neutral. Computed reactively from the reach query.
struct MirrorView: View {
    let target: Target

    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase
    @Query private var allReaches: [Reach]
    @State private var unlocked = false

    // 0064 — this app's own pause, shown and undone here. The row's long-press
    // menu is quick but hidden; a mirror that has stopped asking has to say so
    // on the screen you land on, and offer the way back.
    @State private var pause = PauseState.shared
    @State private var showPauseSheet = false
    /// Drives the push to this app's journal. State, not a `NavigationLink`, so
    /// the destination outlives the button that opened it (see the words card).
    @State private var showingJournal = false

    /// Non-nil while THIS app is paused. Deliberately not the global pause: the
    /// home banner speaks for that scope, and a mirror claiming to be paused
    /// when the user paused everything would misreport which switch to flip.
    private var pausedUntil: Date? { pause.pausedUntil(app: target.id) }

    init(target: Target) {
        self.target = target
        let id = target.id
        _allReaches = Query(filter: #Predicate { $0.target?.id == id })
    }

    // MARK: derived

    /// The substrate for every statistic on this page: reaches that count for the app.
    /// The `MirrorStats.reaches` rule keeps manual journaling sessions started from this
    /// very screen (0035) from inflating the numbers they sit next to.
    private var reaches: [Reach] { MirrorStats.reaches(allReaches) }

    /// The reach is what we study: every counted reach for this app, whether or not it
    /// ended in a confirmed open. Split today vs all time so a single day reads in
    /// context of the whole history.
    private var reachesAllTime: Int { reaches.count }
    private var todaysReaches: [Reach] { MirrorStats.today(reaches) }
    private var reachesToday: Int { todaysReaches.count }


    // MARK: trend (are you reaching more or less lately?)

    private struct DayPoint: Identifiable {
        let day: Date
        let count: Int
        let isThisWeek: Bool     // shades the bar, so the two compared weeks are visible
        var id: Date { day }
    }

    /// The two rolling-window boundaries. They live here, not in `MirrorStats`, because
    /// the view needs them for bar shading and gridline placement; the *counting* they
    /// used to drive now happens in `MirrorStats.weekOverWeek`.
    private var weekStart: Date? {
        Calendar.current.date(byAdding: .day, value: -6,
                              to: Calendar.current.startOfDay(for: Date()))
    }

    private var priorWeekStart: Date? {
        Calendar.current.date(byAdding: .day, value: -13,
                              to: Calendar.current.startOfDay(for: Date()))
    }

    /// Daily reach counts, oldest → newest, including days with none (so the bars
    /// show the gaps rather than silently compressing them). The shading is the only
    /// view-side concern; the counting is `MirrorStats`.
    private func dailyReaches(lastDays days: Int) -> [DayPoint] {
        let thisWeekStart = weekStart ?? Calendar.current.startOfDay(for: Date())
        return MirrorStats.dailySeries(reaches, days: days).map {
            DayPoint(day: $0.day, count: $0.total, isThisWeek: $0.day >= thisWeekStart)
        }
    }

    /// The trend caption, written as a sentence in the same voice as the headline.
    /// With a full prior week it states both totals, so the claim is checkable
    /// against the bars; younger histories get the week's count alone.
    private var trendNote: String {
        let (now, before, hasFullPriorWeek) = MirrorStats.weekOverWeek(reaches)
        let app = target.displayName
        guard hasFullPriorWeek, before > 0 else {
            // Too little history to compare: the count stands alone, no
            // apology about what the app can't say yet.
            return "You tried to open \(app) \(times(now)) this week."
        }
        let delta = now - before
        guard delta != 0 else {
            return "You tried to open \(app) \(times(now)) this week, the same as the week before."
        }
        let pct = Int((Double(abs(delta)) / Double(before) * 100).rounded())
        let direction = delta < 0 ? "down" : "up"
        return "You tried to open \(app) \(times(now)) this week, \(direction) \(pct)% from \(before) the week before."
    }

    /// "once" / "12 times" — so a sentence never reads "1 times".
    private func times(_ count: Int) -> String {
        count == 1 ? "once" : "\(count) times"
    }

    /// The first reader of `Reach.intercepted` (0064), which 0054 kept dormant for
    /// exactly this. Pause silences the asking, not the counting — so without this
    /// line a paused stretch is indistinguishable here from a reflected one, and
    /// the bars quietly overstate how much of this history was ever asked about.
    /// Scoped to the 14 days the bars above cover, so the caption and the chart
    /// describe the same window.
    private var pausedNote: String? {
        guard let start = priorWeekStart else { return nil }
        let n = reaches.filter { !$0.intercepted && $0.at >= start }.count
        guard n > 0 else { return nil }
        let count = n == 1 ? "One" : "\(n)"
        return "\(count) of these slid by while reflections were paused."
    }

    // MARK: when (the trigger window)

    private struct HourPoint: Identifiable {
        let hour: Int
        let count: Int
        var id: Int { hour }
    }

    /// The hourly shape of every counted reach, all time (decision 2026-08-04,
    /// on review: the trigger window is a trait, not a trend, so the whole
    /// history gets a vote and the chart carries no span label).
    private var byHour: [HourPoint] {
        MirrorStats.byHour(reaches).enumerated().map { HourPoint(hour: $0.offset, count: $0.element) }
    }

    /// The heaviest 3-hour window (wrapping past midnight), as a caption. This is the
    /// insight the chart exists for: the stretch of the day worth interrupting.
    private var peakWindowNote: String? {
        guard let start = MirrorStats.peakWindowStart(byHour.map(\.count)) else { return nil }
        return "You reach for \(target.displayName) most often between \(hourLabel(start)) "
             + "and \(hourLabel((start + 3) % 24))."
    }

    // MARK: your words

    /// The user's own diary lines for this app, newest first. The reflection lives on
    /// the reach itself now (0045), so this is just the reaches that carry words.
    private var recentWords: [Reach] {
        Array(allReaches
            .filter { !($0.reflection ?? "").isEmpty }
            .sorted { $0.at > $1.at }
            .prefix(3))
    }

    /// Locale-aware hour label ("9 PM" or "21", depending on the user's clock).
    private func hourLabel(_ hour: Int) -> String {
        let cal = Calendar.current
        let base = cal.startOfDay(for: Date())
        let date = cal.date(byAdding: .hour, value: hour, to: base) ?? base
        return date.formatted(.dateTime.hour())
    }

    // MARK: body

    var body: some View {
        Group {
            if AppLock.shared.isActive && !unlocked {
                lockScreen
            } else {
                content
            }
        }
        // The lock screen sits on the same paper as the content it guards.
        .background(Tokens.surface.ignoresSafeArea())
        .navigationTitle("\(target.displayName) Mirror")
        .inlineNavigationTitle()
        // Backgrounding re-locks (0054 review): the unlock must not survive a
        // pocketed phone.
        .onChange(of: scenePhase) { _, phase in
            if AppLock.shouldRelock(on: phase) { unlocked = false }
            // 0064 — a timed pause can lapse while this screen sits open.
            if phase == .active { pause.refresh(appIds: [target.id]) }
        }
        // Seed this app's pause: reachable without the home having done it.
        .task { pause.refresh(appIds: [target.id]) }
        .sheet(isPresented: $showPauseSheet) {
            PauseOptionsSheet(app: target.displayName) { preset in
                pause.pause(app: target.id, preset)
            }
        }
    }

    private var lockScreen: some View {
        ContentUnavailableView {
            Label("Private", systemImage: "lock.fill")
        } description: {
            Text("This mirror is locked. Unlock with \(BiometricLock.uiName) to view it.")
        } actions: {
            Button("Unlock") {
                Task { unlocked = await BiometricLock.authenticate(reason: "View your \(target.displayName) mirror") }
            }
            .buttonStyle(.borderedProminent)
        }
        // No auto-auth on appear (0054 review, pass 2): a .task here fires at
        // the wrong moments — under the Settings sheet the instant the lock is
        // armed (silently unlocking this screen beneath it), and during a
        // backgrounding re-lock (failing silently, so no prompt on return).
        // One explicit tap is the honest surface.
    }

    /// The mirror on the design system (0060): paper ground, raised cards,
    /// SectionLabel anchors (the List-header hack this page used to need is
    /// gone with the List). Chart idiom: Swift Charts for the mirror's
    /// aggregates (14 days of bars, the 24h line); the DotPlot for today,
    /// here as on the home. Two idioms, one boundary — history vs today —
    /// and the boundary holds on both screens.
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 0064 — the same banner the home uses for the global pause,
                // scoped to
                // this mirror. A paused app must carry its own way back: the row's
                // long-press menu is the quick path, not the only one.
                if let pausedUntil {
                    PausedBanner(until: pausedUntil,
                                 app: target.displayName) { pause.resume(app: target.id) }
                        .padding(.top, Tokens.Space.s)
                }

                // No header and no label: the sentence says what the number is, in
                // the same plain voice ("you've reached for Reddit 13 times today").
                StatHeadline(todayHeadline)
                    .padding(.top, Tokens.Space.s)

                // Today's reaches for this app as countable dots — the same mark
                // the home uses, sitting bare on the paper above the carded
                // history, so the headline's number is literally countable.
                if !todaysReaches.isEmpty {
                    DotPlot(hourly: MirrorStats.byHour(todaysReaches))
                        .padding(.top, Tokens.Space.l)
                }

                if !reaches.isEmpty {
                    // The same anchor treatment as the sections below, so the
                    // page reads how often / when / why in one voice. "Each
                    // day" carries what a bar is; the axis dates carry the
                    // span; no caption inside the card.
                    SectionLabel("How often you reach for \(target.displayName) each day", tone: .strong)
                        .padding(.top, Tokens.Space.xl)
                    Card {
                        VStack(alignment: .leading, spacing: Tokens.Space.s) {
                            // The two compared weeks are shaded differently, so the
                            // caption's claim ("this week vs the week before") is
                            // visible in the bars rather than being an assertion the
                            // eye can't check.
                            Chart(dailyReaches(lastDays: 14)) { point in
                                BarMark(
                                    x: .value("Day", point.day, unit: .day),
                                    y: .value("Reaches", point.count)
                                )
                                .foregroundStyle(point.isThisWeek ? Tokens.chartPrimary : Tokens.chartMuted)
                            }
                            // Grid lines mark OUR two windows (rolling 7-day periods
                            // ending today), not calendar weeks. Left to itself,
                            // Charts draws Sunday gridlines, which cut straight
                            // through the shaded blocks and make the chart argue with
                            // its own caption.
                            .chartXAxis {
                                AxisMarks(values: [priorWeekStart, weekStart].compactMap { $0 }) { value in
                                    AxisGridLine()
                                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                                }
                            }
                            .chartYAxis { AxisMarks(position: .leading) }
                            .frame(height: 120)

                            Text(trendNote)
                                .font(.amCaption)
                                .foregroundStyle(Tokens.textSecondary)

                            if let pausedNote {
                                Text(pausedNote)
                                    .font(.amCaption)
                                    .foregroundStyle(Tokens.textSecondary)
                            }
                        }
                        .padding(Tokens.Space.m)
                    }
                    .padding(.top, 12)

                    // The trigger window: a line, not bars, so the shape of the day
                    // is what you see.
                    SectionLabel("When you reach for \(target.displayName)", tone: .strong)
                        .padding(.top, Tokens.Space.xl)
                    Card {
                        VStack(alignment: .leading, spacing: Tokens.Space.s) {
                            Chart(byHour) { point in
                                LineMark(
                                    x: .value("Hour", point.hour),
                                    y: .value("Reaches", point.count)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(Tokens.chartPrimary)
                            }
                            .chartXAxis {
                                AxisMarks(values: [0, 6, 12, 18]) { value in
                                    AxisGridLine()
                                    AxisValueLabel {
                                        if let hour = value.as(Int.self) { Text(hourLabel(hour)) }
                                    }
                                }
                            }
                            .chartYAxis { AxisMarks(position: .leading) }
                            .chartXScale(domain: 0...23)
                            .frame(height: 120)

                            if let peakWindowNote {
                                Text(peakWindowNote)
                                    .font(.amCaption)
                                    .foregroundStyle(Tokens.textSecondary)
                            }
                        }
                        .padding(Tokens.Space.m)
                    }
                    .padding(.top, 12)
                }

                // The qualitative layer: your own sentences, not the tallies. Private
                // by the same flat rule as everything else: the app lock, when on,
                // gates this whole screen.
                //
                // "See all entries" is hidden with nothing to see (0067, Ananta),
                // but the push is driven by state rather than by the button's
                // existence — that distinction is the whole 0066 review fix
                // (pass 2), rediscovered the hard way. `recentWords` is a live
                // @Query, so with a plain NavigationLink, deleting your last
                // entry from inside the pushed journal removed the link that was
                // presenting it and popped the user back mid-gesture. A
                // `navigationDestination(isPresented:)` on the container survives
                // its button disappearing underneath it.
                SectionLabel(recentWords.isEmpty
                                ? "Your words for \(target.displayName)"
                                : "Why you reach for \(target.displayName)",
                             tone: .strong)
                    .padding(.top, Tokens.Space.xl)
                Card {
                    if recentWords.isEmpty {
                        // `Card` draws a filled, shadowed surface, so an empty
                        // one is an unlabelled slab (0066). It says what it is
                        // instead, and the button below offers the way out of it.
                        Text("Nothing yet. What you write will show up here.")
                            .font(.amBody)
                            .foregroundStyle(Tokens.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Tokens.Space.m)
                            .padding(.vertical, 12)
                    }
                    ForEach(recentWords, id: \.id) { reach in
                        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                            Text("\u{201C}\(reach.reflection ?? "")\u{201D}")
                                .font(.amBody)
                                .foregroundStyle(Tokens.textPrimary)
                                .lineLimit(3)
                            Text(reach.at.formatted(.relative(presentation: .named)))
                                .font(.amCaption)
                                .foregroundStyle(Tokens.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Tokens.Space.m)
                        .padding(.vertical, 12)
                        CardDivider()
                    }
                    if !recentWords.isEmpty {
                        Button { showingJournal = true } label: {
                            Text("See all entries for \(target.displayName)")
                                .font(.amBody)
                                .foregroundStyle(Color.accentColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, Tokens.Space.m)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)   // always sits under its own SectionLabel now

                // 0067 — writing lives with the words it joins (Ananta), not in
                // the toolbar, where a compose glyph next to the pause glyph
                // made a two-icon cluster that read as one control. Its own
                // button under the group rather than a row inside it: the card
                // holds what the user has already written, and an action that
                // adds to it is not one of its entries.
                //
                // Same session the toolbar button opened: Surface.manual, which
                // is journaling and never counted as a reach (the manual rule
                // in MirrorStats.reaches, 0054).
                Button {
                    ReflectionRouter.shared.begin(targetId: target.id,
                                                  surface: Surface.manual.rawValue)
                } label: {
                    Label("Write a reflection", systemImage: "square.and.pencil")
                        .font(.amBody)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, Tokens.Space.m)
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, Tokens.Space.l)
        }
        // The ground is set once on `body`, so it covers the lock screen too.
        .navigationTitle("\(target.displayName) Mirror")
        .inlineNavigationTitle()
        // Unconditional, and deliberately not attached to the button: this is
        // what lets the journal's own delete empty `recentWords` without the
        // screen the user is standing on being torn down. 0066 — this app's
        // entries, not every app's; the mirror is the only door to the journal.
        .navigationDestination(isPresented: $showingJournal) {
            JournalsListView(target: target)
        }
        .toolbar {
            // Pausing lives here only while this mirror is asking; once paused,
            // the banner above owns the state and the way out of it.
            if pausedUntil == nil {
                ToolbarItem(placement: .compatTopBarTrailing) {
                    Button { showPauseSheet = true } label: {
                        Image(systemName: "zzz")
                    }
                    .accessibilityLabel("Pause \(target.displayName)")
                }
            }
        }
    }

    /// The screen's opening line. A sentence rather than a labelled figure, so nothing
    /// has to explain what the number counts.
    private var todayHeadline: String {
        guard reachesToday > 0 else {
            return "You haven't reached for \(target.displayName) today."
        }
        return "You reached for \(target.displayName) \(times(reachesToday)) today."
    }
}

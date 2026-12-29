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

    /// 0076 — the removal drawer. A mirror is the screen you land on when you
    /// care about one app; it is also where you get to say you are done with it.
    @State private var confirmingRemoval = false
    /// Set by the drawer's confirm, acted on once the drawer has gone. Removing
    /// while it is still up races its dismissal against this screen's own pop.
    @State private var pendingRemoval = false

    // 0064 — this app's own pause, shown and undone here. The row's long-press
    // menu is quick but hidden; a mirror that has stopped asking has to say so
    // on the screen you land on, and offer the way back.
    @State private var pause = PauseState.shared
    /// Watched for the same reason the picker watches it (0090): this line
    /// must go the moment notifications come back.
    @State private var notificationAccess = NotificationState.shared
    @State private var showPauseSheet = false
    @State private var reflectionRouter = ReflectionRouter.shared
    @State private var mirrorRouter = MirrorRouter.shared
    /// Drives the push to this app's journal. State, not a `NavigationLink`, so
    /// the destination outlives the button that opened it (see the words card).
    @State private var showingJournal = false
    /// The push into the Overview, on this app alone (0094). State for the same
    /// reason the journal's is.
    @State private var showingOverview = false
    /// The reconnect banner's push into the connect guide (0087 review).
    @State private var showingSetupGuide = false
    /// 0094 — the walk that connects a mirror of the person's own to an app.
    @State private var connecting = false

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
        /// 0077 — were we watching this day at all? An unobserved day draws no
        /// bar: a zero-height bar and a missing one look alike, but a zero-height
        /// bar is a CLAIM ("you did not reach for it") and this day has none to
        /// make.
        let observed: Bool
        /// Unobserved because tracking had not started yet, rather than because
        /// the mirror was removed. Both hide the bar; only the second is worth
        /// a sentence, and calling the first a removal is a lie the caption used
        /// to tell every new mirror for its first fortnight.
        let beforeTracking: Bool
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
            // Overlap over the whole day, not a probe at one instant — see
            // `Target.observed(on:)`. A day that holds a reach can never come
            // back false, so the chart can never contradict the headline.
            DayPoint(day: $0.day, count: $0.total,
                     isThisWeek: $0.day >= thisWeekStart,
                     observed: target.observed(on: $0.day),
                     beforeTracking: target.isBeforeTracking($0.day))
        }
    }

    /// How many of the charted days nobody was watching (0077). The mirror
    /// declining to let a silence pass for a finding: a bar chart cannot say
    /// why it is empty.
    ///
    /// It had a sibling until 0090 — "N of these slid by while reflections
    /// were paused" — cut on the owner's call ("that doesn't really matter to
    /// the user"), and cut in good time: a Silent mirror would have produced
    /// that line by the dozen, meaning something else entirely. Its removal
    /// left `Reach.intercepted` with no readers at all; the field stays,
    /// written honestly, because dropping it would turn a lightweight
    /// migration into a custom one for no user-visible gain.
    /// Counts ONLY days inside a removal gap. Days before tracking began are
    /// blank too, and they are not this sentence's business: a mirror added
    /// last Tuesday has not been removed from anything, and saying so to every
    /// new app for its first fortnight was the bug this guards.
    private var unobservedNote: String? {
        let days = dailyReaches(lastDays: 14)
            .filter { !$0.observed && !$0.beforeTracking }
            .count
        guard days > 0 else { return nil }
        return days == 1
            ? "One of these days is blank because the mirror was removed."
            : "\(days) of these days are blank because the mirror was removed."
    }

    /// The trend caption, written as a sentence in the same voice as the headline.
    /// With a full prior week it states both totals, so the claim is checkable
    /// against the bars; younger histories get the week's count alone.
    private var trendNote: String {
        // 0077 — the real coverage test, not the first-reach proxy. A week
        // that was only partly watched produces no comparison at all: silence
        // is the correct answer, and the caption below already reads well
        // without one, because a young history produces the same shape.
        let (now, before, hasFullPriorWeek) =
            MirrorStats.weekOverWeek(reaches, observed: target.fullyObserved)
        return Self.trendNote(app: target.displayName, isCustom: target.isCustom,
                              now: now, before: hasFullPriorWeek ? before : 0)
    }

    /// "The last 7 days" and never "this week" (0094). These are the seven days
    /// ending today, and the row under this caption opens the Overview, whose
    /// "This week" starts where the calendar's does. The two are the same days
    /// only on the last day of a week, and saying "this week" for both put two
    /// numbers on one phrase, a tap apart.
    ///
    /// - Parameter isCustom: a mirror somebody named themself. You do not open a
    ///   book, or the TV.
    /// - Parameter before: the seven days before those, or 0 when there is too
    ///   little history to compare: then the count stands alone, with no apology
    ///   about what the app can't say yet.
    static func trendNote(app: String, isCustom: Bool = false, now: Int, before: Int) -> String {
        let act = isCustom ? "You reached for" : "You tried to open"
        let count = "\(act) \(app) \(DayPhrase.times(now, after: app)) in the last 7 days"
        guard before > 0 else { return "\(count)." }
        let delta = now - before
        guard delta != 0 else { return "\(count), the same as in the 7 days before." }
        let pct = Int((Double(abs(delta)) / Double(before) * 100).rounded())
        return "\(count), \(delta < 0 ? "down" : "up") \(pct)% from \(before) in the 7 days before."
    }

    /// The one thing the style row cannot say for itself (0090): a mirror set
    /// to Minimal on a device that has since turned notifications off is
    /// behaving as Silent, and saying nothing here would leave the user
    /// looking at a setting the phone is quietly ignoring. Nothing is
    /// rewritten — granting permission again restores the question — so this
    /// is the only place that difference is visible.
    private var styleNote: String? {
        guard !byHandOnly,
              target.mirrorStyle.isMuted(notificationsAllowed: notificationAccess.allowed)
        else { return nil }
        return "Notifications are off, so this one is just counting."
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
        return "You reach for \(target.displayName) most often \(DayPhrase.peakWindow(from: start))."
    }

    // MARK: your words

    /// The user's own diary lines for this app, newest first. The reflection lives on
    /// the reach itself now (0045), so this is just the reaches that carry words.
    /// Close reflections are NOT here (0087): a session note answers a different
    /// question than "why you reach", so it gets its own section below.
    private func computeRecentWords() -> [Reach] {
        Array(allReaches
            .filter { !($0.reflection ?? "").isEmpty
                      && $0.surface != Surface.closeIntent.rawValue }
            .sorted { $0.at > $1.at }
            .prefix(3))
    }

    /// The close-question answers (0087), newest first — what the time felt
    /// like, said after leaving. Separate from `recentWords` on the owner's
    /// call: reach reasons and session notes read wrong interleaved.
    private func computeRecentCloseWords() -> [Reach] {
        Array(allReaches
            .filter { !($0.reflection ?? "").isEmpty
                      && $0.surface == Surface.closeIntent.rawValue }
            .sorted { $0.at > $1.at }
            .prefix(3))
    }

    /// One quote, shared by the reach-words and close-words cards.
    private func quoteRow(_ reach: Reach) -> some View {
        QuoteRow(words: reach.reflection ?? "",
                 caption: reach.at.formatted(.relative(presentation: .named)))
    }

    /// The one way into the journal (0066). Rendered in the reach-words card
    /// when it exists, else in the close-words card.
    private var journalDoor: some View {
        CardDoor("See all entries for \(target.displayName)") { showingJournal = true }
    }

    // MARK: removal (0076)

    /// Does this app have anything worth reassuring anyone about? The confirm
    /// drops its "history is kept" line when the answer is no.
    ///
    /// Was a four-field `RemovalStakes` while the copy named a reflection count
    /// and talked about Shortcuts; both went, and so did it.
    ///
    /// Every reach, not `reachesAllTime`: that one applies the counting rule,
    /// which drops `manual`-surface reaches because journaling is not reaching
    /// (0054). Correct for statistics, wrong here — an app whose only content
    /// is reflections written from this very screen would be told it had no
    /// history to keep, about the words the user cares most about.
    private var hasHistory: Bool { !allReaches.isEmpty }


    /// Soft removal, always (0016's B2). Nothing here destroys anything: the
    /// row, its UUID and every reach survive, which is why the confirm can be a
    /// single verb with no promise attached to it.
    ///
    /// A "delete my history" verb is deliberately absent (0076 §F). Do not add
    /// one here without reading that section: reflections outlive their reach in
    /// two places a purge cannot reach — the weekly-review JSON on disk, which
    /// carries the words verbatim and never expires, and the model writer, which
    /// has already sent them off-device. Until reporting settles what it keeps,
    /// "delete" would mean less than it says.
    ///
    /// The page closes because `body` sees the mirror go, which is after the
    /// save. Nothing else would do it: `mirrorDestination` falls back to a manual
    /// fetch, so this screen survives the row leaving the home's tracked-only
    /// `@Query`.
    private func remove() {
        target.isTracked = false
        // 0077 — close the observation window. Without this the days after a
        // removal read as observed zeros, which is the ambiguity that doc
        // exists to remove.
        target.endObserving()
        Target.pruneResidue(for: target.id)
        ctx.saveRecordingFailure()
    }

    /// The re-added mirror's door back to the connect guide and its test.
    private var reconnectBanner: some View {
        Card {
            Button { showingSetupGuide = true } label: {
                HStack(spacing: Tokens.Space.m) {
                    Image(systemName: "exclamationmark.circle")
                        .font(.title3)
                        .foregroundStyle(Tokens.textSecondary)
                    VStack(alignment: .leading, spacing: 2) {
                        // "Since it was added", not "since you re-added it":
                        // the same banner also covers a mirror that was never
                        // connected but holds journal entries, where "re-added"
                        // would puzzle. For the re-add case "added" reads as
                        // the re-add, which is the truth that matters here.
                        Text("We haven\u{2019}t seen this mirror run since it was added.")
                            .font(.amBody.weight(.semibold))
                            .foregroundStyle(Tokens.textPrimary)
                        Text("Check the connection, or set it up again.")
                            .font(.amCaption)
                            .foregroundStyle(Tokens.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.amCaption.weight(.semibold))
                        .foregroundStyle(Tokens.textTertiary)
                }
                .padding(Tokens.Space.m)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
        }
    }

    // MARK: body

    /// No reaches recorded AND the automation has never fired: the mirror
    /// cannot honestly report anything, because "no reaches" and "not
    /// connected" look identical from here (Ananta, 2026-08-24). Until the
    /// first firing settles it, this screen IS the setup guide. The moment a
    /// reach lands, the `@Query` re-renders and the report takes over — and a
    /// fired-but-quiet mirror gets the ordinary empty report, which is then
    /// telling the truth. A mirror the person named themself never lands here:
    /// it has nothing to set up (`AutomationVerification.setupPending(for:)`).
    private var needsSetup: Bool {
        allReaches.isEmpty && AutomationVerification.setupPending(for: target)
    }

    /// Nothing but a tap starts this one (0094), so there is no style to show
    /// and no asking to pause.
    private var byHandOnly: Bool { AutomationVerification.isByHandOnly(target) }

    var body: some View {
        Group {
            if AppLock.shared.isActive && !unlocked {
                lockScreen
            } else if needsSetup {
                // Removal goes through the same confirm drawer as the report's
                // own button — one account of the act, one container (0076).
                ShortcutSetupGuide(target: target,
                                   onDone: {},
                                   onUntrack: { confirmingRemoval = true },
                                   chrome: .underNavigationBar)
            } else {
                content
            }
        }
        // 0076 — a drawer, not a `confirmationDialog`: on iOS 26 the dialog
        // renders as a popover anchored to the button, too narrow for a list
        // and with no visible cancel. On `body`, not `content`, so the setup
        // state's remove row reaches it too.
        .sheet(isPresented: $confirmingRemoval) {
            if pendingRemoval {
                pendingRemoval = false
                remove()
            }
        } content: {
            RemoveMirrorSheet(target: target, hasHistory: hasHistory) {
                pendingRemoval = true
            }
        }
        // 0094 — on `body` for the same reason: from the setup state there is
        // no `content` to hear it.
        .dismissed(when: !target.isTracked)
        // 0094 — on `body` too. The automation firing for the first time takes
        // away the row that opened this, and the app lock takes the whole page,
        // and neither may close a walk somebody is halfway through.
        .compatFullScreenCover(isPresented: $connecting) {
            NavigationStack {
                AddMirrorFlow(target: target, asksStyle: true,
                              onClose: { connecting = false })
            }
        }
        // The lock screen sits on the same paper as the content it guards.
        .background(Tokens.surface.ignoresSafeArea())
        // The setup state announces itself in the bar (Ananta, 2026-08-24):
        // "<App> Mirror" over the connect guide read as a mirror that had
        // somehow gone wrong. Same phrase as the add-a-mirror cover, so the
        // screen is recognisably the same one wherever it appears.
        .navigationTitle(needsSetup ? "Set Up \(target.displayName)"
                                    : "\(target.displayName) Mirror")
        .inlineNavigationTitle()
        // Backgrounding re-locks (0054 review): the unlock must not survive a
        // pocketed phone.
        .onChange(of: scenePhase) { _, phase in
            if AppLock.shouldRelock(on: phase) { unlocked = false }
            // 0064 — a timed pause can lapse while this screen sits open.
            if phase == .active { pause.refresh(appIds: [target.id]) }
        }
        // The stand-down (0087 review pass 4, TargetsListView's pattern): an
        // externally-fired reflection sweeps presented UI through UIKit,
        // which never resyncs SwiftUI's bindings — without this reset the
        // swept sheet still reads as presented and re-asserts itself after
        // the reflection. A manual reflection keeps its view of the screen.
        .onChange(of: reflectionRouter.pending) { _, pending in
            guard let pending, !pending.startsInApp else { return }
            confirmingRemoval = false
            showPauseSheet = false
            connecting = false
        }
        // "See your mirror", from a question that came up over a page pushed from
        // here (0094). This mirror is where the home's path already ends, so
        // nothing there would close that page.
        .onChange(of: mirrorRouter.pendingTargetId) { _, asked in
            guard asked == target.id else { return }
            showingJournal = false
            showingOverview = false
            showingSetupGuide = false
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
                Task { unlocked = await BiometricLock.authenticate(reason: "View your \(MirrorName.afterArticle(target.displayName)) mirror") }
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
                // Filtered+sorted ONCE per body pass (0087 review): as
                // computed properties these ran a full sort of `allReaches`
                // on every one of their ~13 reads below, per render of a
                // screen that re-renders on each keystroke-adjacent change
                // to the live @Query.
                let recentWords = computeRecentWords()
                let recentCloseWords = computeRecentCloseWords()
                // 0064 — the same banner the home uses for the global pause,
                // scoped to
                // this mirror. A paused app must carry its own way back: the row's
                // long-press menu is the quick path, not the only one.
                if let pausedUntil {
                    PausedBanner(until: pausedUntil,
                                 app: target.displayName) { pause.resume(app: target.id) }
                        .padding(.top, Tokens.Space.s)
                }

                // History exists but no firing has been seen since this
                // mirror was (re)added — Ananta's re-add edge (2026-08-24):
                // the report is real, the connection is unproven, and before
                // this the only road back to the guide was remove-and-re-add.
                // One quiet door; the report stays the screen.
                if AutomationVerification.setupPending(for: target) {
                    reconnectBanner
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

                // 0094 — the act this page is for, on a mirror that may have no
                // other way to hear about it. High up, where "Write a
                // Reflection" is not, because it is tapped on the way to
                // something. It counts and that one does not.
                if target.isCustom {
                    PrimaryAction(CustomMirrorCopy.reachAction) {
                        ByHandReach.begin(targetId: target.id)
                    }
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
                            // caption's claim ("the last 7 days vs the 7 before") is
                            // visible in the bars rather than being an assertion the
                            // eye can't check.
                            Chart(dailyReaches(lastDays: 14).filter(\.observed)) { point in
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

                            if let unobservedNote {
                                Text(unobservedNote)
                                    .font(.amCaption)
                                    .foregroundStyle(Tokens.textSecondary)
                            }
                        }
                        .padding(Tokens.Space.m)

                        // 0094 — these bars are the last fortnight and this
                        // screen cannot go back; the Overview can.
                        CardDivider()
                        CardDoor("See earlier weeks and months") { showingOverview = true }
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
                                        if let hour = value.as(Int.self) { Text(DayPhrase.hour(hour)) }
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
                // The whole section is gone with nothing in it (0067, Ananta):
                // no heading, no card. A label reading "Your words for
                // Instacart" over an empty slab announced an absence nobody
                // asked about; the write button below is the only thing an
                // empty mirror has to say, and it says it without a preamble.
                //
                // When the section IS here, "See all entries" is a plain Button
                // over a state-driven destination, never a NavigationLink. That
                // distinction is the 0066 review fix (pass 2): `recentWords` is
                // a live @Query, so a link gated on it vanished mid-gesture when
                // the user deleted their last entry from inside the very journal
                // it was presenting, popping them back here. See the
                // `navigationDestination(isPresented:)` below.
                if !recentWords.isEmpty {
                    SectionLabel("Why you reach for \(target.displayName)", tone: .strong)
                        .padding(.top, Tokens.Space.xl)
                    Card {
                        ForEach(recentWords, id: \.id) { reach in
                            quoteRow(reach)
                            CardDivider()
                        }
                        journalDoor
                    }
                    .padding(.top, 12)
                }

                // 0087 — the close question's answers, in their own section,
                // gone entirely when there are none (the same 0067 rule as
                // the reach words above). Separated on the owner's call:
                // "why you reach" and "how the time felt" are different
                // registers and read wrong interleaved.
                if !recentCloseWords.isEmpty {
                    SectionLabel("What you noticed after \(target.displayName)", tone: .strong)
                        .padding(.top, Tokens.Space.xl)
                    Card {
                        ForEach(recentCloseWords, id: \.id) { reach in
                            quoteRow(reach)
                            // The journal door lives in the reach card when
                            // that card exists; when close words are the ONLY
                            // words, it lives here instead — the journal must
                            // always have a door (0066: entries the user can
                            // neither see nor remove are the forbidden
                            // state), and it was gated on reach words alone
                            // (0087 review).
                            if reach.id != recentCloseWords.last?.id || recentWords.isEmpty {
                                CardDivider()
                            }
                        }
                        if recentWords.isEmpty { journalDoor }
                    }
                    .padding(.top, 12)
                }

                // 0090 — how this mirror asks. The settings row ENDS the
                // report and the two acts follow it, which is the order the
                // screen reads in (Ananta, 2026-09-07). The other way round,
                // "Write a Reflection" landed directly under "When you reach
                // for Reddit" on a mirror with no words yet, and a capsule
                // under a section label reads as that section's button.
                SectionLabel("This mirror", tone: .strong)
                    .padding(.top, Tokens.Space.xl)
                Card {
                    if !byHandOnly { MirrorStyleRow(target: target) }
                    if target.isCustom {
                        CustomMirrorRows(target: target) { connecting = true }
                    }
                }
                .padding(.top, 12)
                if let note = styleNote {
                    Text(note)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Tokens.Space.xs)
                        .padding(.top, Tokens.Space.s)
                }
                CooldownNote(target: target)   // 0094

                // The two acts, together and last. Unconditional (0067,
                // Ananta): an empty mirror is exactly where writing matters
                // most, so this is the one thing that never depends on there
                // already being words. The design system's ink capsule rather
                // than a system-tinted button, carrying the compose glyph the
                // toolbar gave up — two icons up there read as a single
                // control.
                //
                // Same session the toolbar button opened: Surface.manual,
                // which is journaling and never counted as a reach (the
                // manual rule in MirrorStats.reaches, 0054).
                PrimaryAction("Write a Reflection", systemImage: "square.and.pencil") {
                    ReflectionRouter.shared.begin(targetId: target.id,
                                                  surface: Surface.manual.rawValue)
                }
                // A fixed gap now, not one that depended on whether words were
                // above: what is above is always the style card.
                .padding(.top, Tokens.Space.xl)

                // 0076 — the way out, at the end of the report rather than in
                // the toolbar: removing a mirror should cost a scroll past
                // everything the mirror has to say. Below the primary, never
                // above it. The ActionStack rule (secondaries above the
                // primary, so the capsule lands on identical pixels) is about
                // action screens; this is a report that ends in one capsule.
                DestructiveAction("Remove Mirror") { confirmingRemoval = true }
                    .padding(.top, Tokens.Space.m)
                    .accessibilityHint(byHandOnly
                        ? CustomMirrorCopy.removeHint(target.displayName)
                        : "Stops asking before \(target.displayName) opens")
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
        .navigationDestination(isPresented: $showingOverview) {
            OverviewView(OverviewPlace(filter: OverviewFilter(target.id)))
        }
        .navigationDestination(isPresented: $showingSetupGuide) {
            ShortcutSetupGuide(target: target,
                               onDone: { showingSetupGuide = false },
                               onUntrack: nil,
                               chrome: .underNavigationBar)
                .navigationTitle("Set Up \(target.displayName)")
                .inlineNavigationTitle()
        }
        .toolbar {
            // Pausing lives here only while this mirror is asking; once paused,
            // the banner above owns the state and the way out of it.
            if pausedUntil == nil && !byHandOnly {
                ToolbarItem(placement: .compatTopBarTrailing) {
                    Button { showPauseSheet = true } label: {
                        Image(systemName: "zzz")
                    }
                    .accessibilityLabel("Pause \(target.displayName) reflections")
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
        let app = target.displayName
        return "You reached for \(app) \(DayPhrase.times(reachesToday, after: app)) today."
    }
}

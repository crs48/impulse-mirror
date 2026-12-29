import XCTest
import SwiftUI
import SwiftData
@testable import ImpulseMirror

#if canImport(UIKit)
import UIKit

/// Pixel goldens for the design-system components (0060) — the visual
/// regression guard the token/component refactor otherwise lacks. Every
/// case renders in BOTH appearances (phase 5): `<name>.png` is light and
/// `<name>-dark.png` is night, so the palette cannot rot unnoticed.
///
/// Goldens live in `ImpulseMirrorTests/ComponentSnapshots/`, located via
/// `#filePath` like the review goldens. A missing golden is recorded and the
/// test fails once, asking for a re-run; re-record after a deliberate visual
/// change with:
///
/// ```sh
/// TEST_RUNNER_RECORD_SNAPSHOTS=1 xcodebuild -project ImpulseMirror.xcodeproj \
///   -scheme ImpulseMirror -destination "id=<sim>" \
///   -only-testing:ImpulseMirrorTests/ComponentSnapshotTests test
/// ```
///
/// The suite pins itself to the simulator runtime the goldens were recorded
/// on (`goldenMajorOS`) and skips elsewhere, because text rasterization is
/// not portable across runtimes. Within that runtime the comparison is
/// deliberately tight: per-channel delta ≤ 4, at most 0.05% of pixels.
@MainActor
final class ComponentSnapshotTests: XCTestCase {

    // MARK: - The components

    func testPrimaryAction() throws {
        try snapshot("primary-action", width: 390) {
            PrimaryAction("Open Reddit") {}
        }
    }

    func testSecondaryAction() throws {
        try snapshot("secondary-action", width: 390) {
            SecondaryAction("See your Reddit mirror") {}
        }
    }

    func testActionStack() throws {
        try snapshot("action-stack", width: 390) {
            ActionStack {
                SecondaryAction("See your Reddit mirror") {}
                PrimaryAction("Open Reddit") {}
            }
        }
    }

    /// The style picker's three drawings (0090). A golden apiece, because the
    /// whole job of these is to be told apart at a glance: the point of the
    /// set is the contrast between them, and a change that quietly made two
    /// of them look alike would pass every other test in this suite.
    func testMirrorStyleArt() throws {
        // 440 rather than the usual 390: three 128pt drawings plus their
        // gaps do not fit a phone width, and a clipped golden compares the
        // clip rather than the art.
        try snapshot("mirror-style-art", width: 440) {
            HStack(spacing: Tokens.Space.m) {
                ForEach(MirrorStyle.allCases, id: \.self) { MirrorStyleArt(style: $0) }
            }
            .padding(Tokens.Space.m)
        }
    }

    /// The picker itself, in each of its three states. What this pins that
    /// the art golden cannot: that the preview, the chips and the description
    /// all move together, and that the permission sentence appears under
    /// Minimal and under nothing else.
    ///
    /// The refused state is not here — it is view-internal `@State`, reachable
    /// only by tapping Done against a device that says no, which is a device
    /// test rather than a golden.
    func testStylePicker() throws {
        for style in MirrorStyle.allCases {
            try snapshot("style-picker-\(style.rawValue)", width: 390, height: 620) {
                StylePickerView(app: "Reddit", current: style) { _ in }
            }
        }
    }

    func testCardWithAppRows() throws {
        try snapshot("card-app-rows", width: 390) {
            Card {
                AppRow(name: "Reddit", detail: "14 today")
                CardDivider(inset: Tokens.rowDividerInset)
                AppRow(name: "Instagram", detail: "4 today")
                CardDivider(inset: Tokens.rowDividerInset)
                AppRow(name: "Slack", detail: "5 today")
            }
            .padding(Tokens.gutter)
        }
    }

    /// The rows of the Overview and of the home at the largest size (0094). The
    /// name took the whole width, and 96 reaches were drawn as "9"; and beside the
    /// mark for a mirror that needs setting up, "YouTube" was broken into four.
    func testACountIsNeverCut() throws {
        try snapshot("card-app-rows-counts-a11y", width: 375, type: .accessibility5) {
            Card {
                AppRow(name: "YouTube", detail: "96", accessory: .none)
                CardDivider(inset: Tokens.rowDividerInset)
                AppRow(name: "Instagram", detail: "208 today")
                CardDivider(inset: Tokens.rowDividerInset)
                AppRow(name: "YouTube", detailSymbol: "exclamationmark.circle")
            }
            .padding(Tokens.gutter)
        }
    }

    /// The Overview's week (0094), as usual and where it has the least room: the
    /// narrowest phone, inside its card, with large text. The days go by name in
    /// the first and by initial in the second, where the names ran into each
    /// other. And of three days that tie for the busiest, the latest wears the
    /// number.
    func testOverviewChart() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]))
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US")
        let monday = cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!
        let reddit = Target(displayName: "Reddit", urlScheme: "reddit")
        ctx.insert(reddit)
        reddit.beginObserving(at: monday.addingTimeInterval(-90 * 86_400), in: ctx)
        /// As many reaches as the numbers say, one step apart from `start`.
        func page(_ period: OverviewPeriod, _ counts: [Int], from start: Date, every days: Int) -> OverviewPage {
            let reaches = counts.enumerated().flatMap { step, count in
                (0..<count).map { _ in
                    Reach(target: reddit, at: start.addingTimeInterval(Double(step * days) * 86_400),
                          surface: Surface.appIntent.rawValue, intercepted: true)
                }
            }
            for reach in reaches { ctx.insert(reach) }
            return OverviewPage(period: period, apps: [reddit], reaches: [reddit.id: reaches],
                                now: monday.addingTimeInterval(20 * 86_400))
        }
        func card(_ page: OverviewPage) -> some View {
            Card { OverviewChart(bars: page.bars, axis: page.period).padding(Tokens.Space.m) }
                .padding(Tokens.gutter)
        }

        let week = card(page(OverviewPeriod(.week, containing: monday, calendar: cal), [1, 3, 2, 3, 3, 0],
                             from: monday, every: 1))
        try snapshot("overview-chart", width: 390) { week }
        try snapshot("overview-chart-small-phone", width: 320, type: .xxxLarge) { week }

        // Chosen dates, from one Wednesday to another. A bar is a week, and the
        // first and the last are faint because the dates cut them short.
        let october = cal.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 9))!
        let weeks = OverviewPeriod(october...monday.addingTimeInterval(2 * 86_400), calendar: cal)
        let chosen = card(page(weeks, [5, 9, 12, 7, 0, 14, 10, 11, 4], from: october, every: 7))
        try snapshot("overview-chart-weeks", width: 390) { chosen }
    }

    /// The number stays inside the chart over the first bar and over the last,
    /// again where there is the least room. It ran into the counts beside the
    /// one, and the other pushed it off the card.
    func testTheNumberStaysInsideTheChart() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US")
        let day = OverviewPeriod(.day, containing: cal.date(from: DateComponents(year: 2026, month: 12, day: 9))!,
                                 calendar: cal)
        func chart(busiest: Int) -> some View {
            let bars = (0..<24).map { hour in
                OverviewPage.Bar(slot: hour, count: hour == busiest ? 1_450 : 300 + 20 * hour, name: "")
            }
            return Card { OverviewChart(bars: bars, axis: day, height: 120).padding(Tokens.Space.m) }
        }
        try snapshot("overview-chart-edges", width: 320, type: .xxxLarge) {
            VStack(spacing: Tokens.Space.m) {
                chart(busiest: 0)
                chart(busiest: 23)
            }
            .padding(Tokens.gutter)
        }
    }

    /// The refused note (0090), which shipped illegible: it sits on
    /// `Tokens.chip`, the sand that does NOT darken at night, so anything in
    /// `textPrimary` inverts to bone and disappears into it. A golden in both
    /// appearances is the only thing that catches that class of mistake, and
    /// this one already got past a device build.
    func testRefusedNoteReadsOnSand() throws {
        try snapshot("refused-note", width: 390) {
            SandNote(text: "Notifications are off. Turn them on in Settings to use Minimal.",
                     action: "Open Settings") {}
                .padding(Tokens.gutter)
        }
    }

    func testStatHeadline() throws {
        try snapshot("stat-headline", width: 390) {
            StatHeadline("You reached for your apps 23 times today")
                .padding(Tokens.gutter)
        }
    }

    func testSectionLabelTones() throws {
        try snapshot("section-labels", width: 390) {
            VStack(spacing: Tokens.Space.s) {
                SectionLabel("Your mirrors")
                SectionLabel("When you reach", tone: .strong)
            }
            .padding(Tokens.gutter)
        }
    }

    func testDotPlot() throws {
        // A fixed histogram: quiet morning, midday cluster, evening tail,
        // plus out-of-window reaches (7am, 11pm) that land in the gutters.
        var hourly = Array(repeating: 0, count: 24)
        hourly[7] = 1; hourly[9] = 1; hourly[11] = 3; hourly[12] = 4
        hourly[13] = 2; hourly[14] = 6; hourly[16] = 2; hourly[18] = 1
        hourly[19] = 1; hourly[23] = 2
        return try snapshot("dot-plot", width: 390) {
            DotPlot(hourly: hourly)
                .padding(Tokens.gutter)
        }
    }

    /// 0073 — a column past the cap. It draws eight dots and says nothing:
    /// the marker this case was written for (a plus in the top dot) came off
    /// on device. The golden stays, because "an hour of 19 draws exactly the
    /// same column as an hour of 8" is the behaviour, and a marker creeping
    /// back in would change it.
    func testDotPlotOverflowColumn() throws {
        var hourly = Array(repeating: 0, count: 24)
        hourly[9] = 2; hourly[11] = 8; hourly[12] = 4; hourly[14] = 19
        hourly[16] = 3; hourly[18] = 1; hourly[23] = 9
        return try snapshot("dot-plot-overflow", width: 390) {
            DotPlot(hourly: hourly)
                .padding(Tokens.gutter)
        }
    }

    /// Both chip states side by side (0071). The pair is the point: the
    /// selected one is a sand fill with its outline *gone*, because an outline
    /// around a filled capsule reads as a second edge on one object.
    func testChipStates() throws {
        try snapshot("chip-states", width: 390) {
            HStack(spacing: 10) {
                Chip("Killing time") {}
                Chip("Relaxing", isSelected: true) {}
            }
            .padding(Tokens.gutter)
        }
    }

    /// The drawer at its widest question — five options over three rows, which
    /// is what its least height is sized for. Golden because the flow layout
    /// is hand-rolled and a wrap that changes is a wrap nobody would notice.
    func testGuidedDrawer() throws {
        var answers = GuidedAnswers()
        answers.choose(1)   // past question one, so Back is live
        return try snapshot("guided-drawer", width: 390, height: 360) {
            GuidedDrawer(appName: "Twitter", answers: answers,
                         onChoose: { _ in }, onBack: {}, onDismiss: {})
        }
    }

    /// The question somebody tapped on its notification takes a second line,
    /// and with a name of their own on a narrow phone a third (0094). There are
    /// five whole chips under it either way.
    func testGuidedDrawerFromTheNotification() throws {
        try snapshot("guided-drawer-notification", width: 375, height: 380) {
            GuidedDrawer(appName: "Instagram",
                         answers: GuidedAnswers(script: GuidedScript.fromNotification),
                         onChoose: { _ in }, onBack: {}, onDismiss: {})
        }
        try snapshot("guided-drawer-notification-narrow", width: 320, height: 380) {
            GuidedDrawer(appName: "Grand Theft Auto on the PlayStation",
                         answers: GuidedAnswers(script: GuidedScript.fromNotificationCustom),
                         onChoose: { _ in }, onBack: {}, onDismiss: {})
        }
    }

    /// A keyboard does not resize itself per key: whichever script it asks, the
    /// drawer is as high at the last question as at the first (0094).
    func testGuidedDrawerKeepsItsHeight() {
        for script in [GuidedScript.standard, GuidedScript.standardCustom,
                       GuidedScript.fromNotification, GuidedScript.fromNotificationCustom,
                       GuidedScript.afterClosing] {
            for type in [DynamicTypeSize.xSmall, .large, .accessibility1] {
                var heights: [CGFloat] = []
                var answers = GuidedAnswers(script: script)
                while !answers.isComplete {
                    let drawer = GuidedDrawer(appName: "Grand Theft Auto on the PlayStation",
                                              answers: answers,
                                              onChoose: { _ in }, onBack: {}, onDismiss: {})
                        .dynamicTypeSize(type)
                    heights.append(UIHostingController(rootView: drawer)
                        .sizeThatFits(in: CGSize(width: 320, height: 2000)).height)
                    answers.choose(0)
                }
                XCTAssertEqual(Set(heights).count, 1, "\(script[0].prompt) at \(type): \(heights)")
            }
        }
    }

    // MARK: - The home screen's states (0060)

    private static let homeRows: [HomeScroll.Row] = [
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
              name: "Reddit", count: "14 today"),
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
              name: "Instagram", count: "4 today"),
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
              name: "Slack", count: "5 today"),
    ]

    /// A pinned Tuesday for the date line, so goldens survive the calendar.
    private static var pinnedDate: Date {
        var parts = DateComponents()
        parts.year = 2026; parts.month = 7; parts.day = 21; parts.hour = 12
        return Calendar.current.date(from: parts)!
    }

    private static var homeHistogram: [Int] {
        var hourly = Array(repeating: 0, count: 24)
        hourly[9] = 1; hourly[11] = 3; hourly[12] = 4; hourly[13] = 2
        hourly[14] = 6; hourly[16] = 2; hourly[18] = 1; hourly[19] = 1
        return hourly
    }

    /// The fourteen swipeable days ending on the pinned Tuesday (0073).
    private static var homeDays: [Date] {
        DayWindow.days(earliest: .distantPast, now: pinnedDate)
    }

    /// A home built for one day of that window. Everything the pager would ask
    /// the store for is a fixture here, so the goldens pin the arrangement and
    /// nothing else.
    private static func home(day: Date? = nil,
                             greeting: String = "Good evening.",
                             headline: String,
                             hourly: [Int]? = nil,
                             pausedUntil: Date? = nil,
                             review: StoredReview? = nil,
                             rows: [HomeScroll.Row]? = nil) -> HomeScroll {
        let shown = day ?? homeDays.last!
        return HomeScroll(pausedUntil: pausedUntil,
                          date: pinnedDate,
                          greeting: greeting,
                          days: homeDays,
                          selectedDay: .constant(shown),
                          page: { _ in
                              DayPage(headline: headline,
                                      hourly: hourly ?? homeHistogram)
                          },
                          pagesDays: false,
                          review: review,
                          rows: rows ?? homeRows)
    }

    func testHomeNormal() throws {
        try snapshot("home-normal", width: 390, height: 730) {
            Self.home(headline: "You reached for your apps 23 times today").content
        }
    }

    /// 0094 — with a mirror the person named themself, which may be a book, the
    /// home speaks of mirrors and of "something" instead of apps.
    func testHomeWithAMirrorOfOnesOwn() throws {
        var home = Self.home(headline: "You reached for something 23 times today",
                             rows: [.init(id: Self.homeRows[0].id, name: "The Hobbit", count: "14 today")]
                                 + Self.homeRows.dropFirst())
        home.onlyApps = false
        try snapshot("home-own-mirror", width: 390, height: 730) { home.content }
    }

    /// 0073 — the plot renders on a day with nothing in it rather than
    /// vanishing. Every page has to be the same height, and an empty field is
    /// the honest way to say the day was quiet.
    func testHomeQuietDay() throws {
        try snapshot("home-quiet", width: 390, height: 730) {
            Self.home(greeting: "Good morning.",
                      headline: "You haven't reached for your apps today",
                      hourly: Array(repeating: 0, count: 24)).content
        }
    }

    /// 0073 — a past day: the date line goes, the display line names the day
    /// where the greeting stands on today, and the rows lose the word "today".
    func testHomeYesterday() throws {
        try snapshot("home-yesterday", width: 390, height: 730) {
            // No day in the sentence: "Yesterday." above it already said which.
            Self.home(day: Self.homeDays[Self.homeDays.count - 2],
                      headline: "You reached for your apps 106 times",
                      hourly: Self.busyHistogram,
                      rows: Self.pastDayRows).content
        }
    }

    /// 0073 — the emptiest page there is: a past day with nothing on it, which
    /// must still be exactly as tall as a busy one.
    func testHomePastEmptyDay() throws {
        try snapshot("home-past-empty", width: 390, height: 730) {
            Self.home(day: Self.homeDays[Self.homeDays.count - 6],
                      headline: "You didn't reach for your apps",
                      hourly: Array(repeating: 0, count: 24),
                      rows: Self.emptyDayRows).content
        }
    }

    /// The weekly review rides above the greeting as an in-app notification
    /// (2026-07-31). Unviewed, so the dot shows.
    func testHomeWithUnviewedReview() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let stored = StoredReview(weekEnding: "2026-07-19",
                                  generatedAt: Self.pinnedDate,
                                  writer: "template",
                                  digest: digest,
                                  review: .empty,
                                  viewedAt: nil)
        return try snapshot("home-review", width: 390, height: 820) {
            Self.home(headline: "You reached for your apps 23 times today",
                      review: stored).content
        }
    }

    func testHomePaused() throws {
        // `.distantFuture` hits PausePhrase's "until you unpause" branch, the
        // only wording that is independent of the wall clock.
        try snapshot("home-paused", width: 390, height: 700) {
            Self.home(headline: "You reached for your apps 23 times today",
                      pausedUntil: .distantFuture).content
        }
    }

    /// 0094 — the once-ever card about an app that opened with no question, on
    /// a device with notifications off (two ways out of it) and on (one).
    func testHomeWithTheCooldownCard() throws {
        for (name, notifies) in [("home-cooldown", false), ("home-cooldown-notifies", true)] {
            var home = Self.home(headline: "You reached for your apps 23 times today")
            home.cooldownCard = CooldownCard(app: "Instagram", length: .oneHour, notifies: notifies)
            try snapshot(name, width: 390, height: 700) { home.content }
        }
    }

    /// 0064 — one app paused, the rest still asking. The paused row trades its
    /// count for the single word "Paused" (0067); the still-counting promise
    /// moved to the pause sheet and the banner.
    func testHomeWithOneAppPaused() throws {
        try snapshot("home-app-paused", width: 390, height: 730) {
            Self.home(headline: "You reached for your apps 23 times today",
                      rows: Self.pausedAppRows).content
        }
    }

    /// 0073 — the same paused app, one day back. "Paused" is a statement about
    /// now, so on a past page the row shows that day's count instead: otherwise
    /// one row answers a different question than the two beside it, and the
    /// day's number for that app is unreachable from the home. The golden is
    /// the record of that call, which was a judgment rather than a fix.
    func testHomePastDayWithAnAppPaused() throws {
        try snapshot("home-past-app-paused", width: 390, height: 730) {
            Self.home(day: Self.homeDays[Self.homeDays.count - 2],
                      headline: "You reached for your apps 106 times",
                      hourly: Self.busyHistogram,
                      rows: Self.pastDayRows.map { row in
                          guard row.name == "Instagram" else { return row }
                          var paused = row
                          paused.pausedUntil = .distantFuture
                          return paused
                      }).content
        }
    }

    /// The composition that has to stay legible (0064): the global banner AND a
    /// per-app label at once. The row keeps its own state under the banner, so
    /// "Resume reflections" never silently promises this app back.
    func testHomePausedGloballyAndPerApp() throws {
        try snapshot("home-paused-both", width: 390, height: 700) {
            Self.home(headline: "You reached for your apps 23 times today",
                      pausedUntil: .distantFuture,
                      rows: Self.pausedAppRows).content
        }
    }

    /// A busy day, with one hour past the cap so the overflow dot is in the
    /// golden (0073).
    private static var busyHistogram: [Int] {
        var hourly = Array(repeating: 0, count: 24)
        hourly[7] = 3; hourly[9] = 2; hourly[10] = 4; hourly[11] = 11
        hourly[12] = 3; hourly[13] = 5; hourly[14] = 9; hourly[15] = 4
        hourly[16] = 2; hourly[17] = 6; hourly[18] = 3; hourly[19] = 2
        hourly[22] = 4
        return hourly
    }

    /// The same rows on a past day: counts without the word "today" (0073).
    private static var pastDayRows: [HomeScroll.Row] {
        [.init(id: homeRows[0].id, name: "Reddit", count: "61"),
         .init(id: homeRows[1].id, name: "Instagram", count: "28"),
         .init(id: homeRows[2].id, name: "Slack", count: "17")]
    }

    private static var emptyDayRows: [HomeScroll.Row] {
        homeRows.map { .init(id: $0.id, name: $0.name, count: "0") }
    }

    /// `homeRows` with Instagram paused indefinitely — `.distantFuture` keeps the
    /// wording independent of the wall clock.
    private static var pausedAppRows: [HomeScroll.Row] {
        homeRows.map { (row: HomeScroll.Row) -> HomeScroll.Row in
            guard row.name == "Instagram" else { return row }
            var paused = row
            paused.pausedUntil = .distantFuture
            return paused
        }
    }

    // MARK: - The add screen's states (0061)

    /// `TrackedAppsView` needs SwiftData, so these pin the pieces it composes
    /// rather than the view: the same Card + row + SectionLabel arrangement in
    /// its three states. The ranking itself is covered by `AppSearchTests`.
    /// The plain-list shape (2026-08-04): no card, hairlines inset past the
    /// icon, letter headers tight above their rows. An untracked row carries
    /// nothing on its trailing edge (2026-08-07): the plus went, so the goldens
    /// go with it.
    private static func catalogRows(_ names: [String], tracked: Set<String> = [],
                                    indexInset: CGFloat = 22) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(names.enumerated()), id: \.offset) { i, name in
                HStack(spacing: Tokens.Space.m) {
                    Image(systemName: "square.grid.2x2")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .foregroundStyle(tracked.contains(name) ? Tokens.textPrimary : Tokens.textSecondary)
                    Text(name).font(.amBody).foregroundStyle(Tokens.textPrimary)
                    Spacer(minLength: Tokens.Space.s)
                }
                .padding(.leading, Tokens.gutter)
                .padding(.trailing, Tokens.gutter + indexInset)
                .frame(minHeight: Tokens.rowHeight)
                if i < names.count - 1 {
                    CardDivider(inset: Tokens.rowDividerInset).padding(.trailing, indexInset)
                }
            }
        }
    }

    /// Alphabetical sections with the letter rail (2026-08-04, App Library
    /// shape). The rail is rendered alongside so the goldens carry the whole
    /// arrangement, not just the rows.
    func testAddScreenBrowsing() throws {
        try snapshot("catalog-browsing", width: 390) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("A", tone: .strong)
                    .padding(.top, Tokens.Space.l).padding(.bottom, Tokens.Space.xs)
                    .padding(.leading, Tokens.gutter)
                Self.catalogRows(["AP News", "Amazon", "Apple Music"], tracked: ["Amazon"])
                SectionLabel("B", tone: .strong)
                    .padding(.top, Tokens.Space.l).padding(.bottom, Tokens.Space.xs)
                    .padding(.leading, Tokens.gutter)
                Self.catalogRows(["BeReal", "Best Buy", "Bloomberg"])
            }
            .overlay(alignment: .trailing) {
                SectionIndexBar(letters: ["A", "B", "C", "D", "E", "F", "G", "H",
                                          "I", "J", "K", "L", "M", "N", "#"]) { _ in }
                    .frame(height: 300)
            }
        }
    }

    func testAddScreenSearchResults() throws {
        try snapshot("catalog-results", width: 390) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("Results", tone: .strong)
                    .padding(.top, Tokens.Space.l).padding(.bottom, Tokens.Space.xs)
                    .padding(.leading, Tokens.gutter)
                Self.catalogRows(["Messenger", "Facebook Messenger"], indexInset: 0)
            }
        }
    }

    func testAddScreenNoMatches() throws {
        try snapshot("catalog-empty", width: 390) {
            Text("No apps match \u{201C}zzz\u{201D}.")
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.xl)
        }
    }

    // MARK: - The intercept mic and its meter (0068)

    /// The disc at rest and recording. It reads no level of its own —
    /// the meter beside it carries all of that — so these need nothing pinned.
    func testHeroMicAtRest() throws {
        try snapshot("tap-mic-rest", width: 200) {
            TapToSpeakMic().padding(30)
        }
    }

    /// Recording lives on the same disc: a stop button, rather than the
    /// waveform and pair of discs this used to swap the screen out for.
    func testHeroMicRecording() throws {
        try snapshot("tap-mic-recording", width: 200) {
            TapToSpeakMic(isRecording: true).padding(30)
        }
    }

    /// The same disc at the compose row's 44pt. The stop glyph is sized by a
    /// rule (0.90 of glyphSize), not a pin, so the small size gets its own
    /// golden: at 18pt the rule lands on 16.2, and only pixels can say
    /// whether that still reads smaller than the mic it replaces.
    func testSmallMicRecording() throws {
        try snapshot("tap-mic-small-recording", width: 140) {
            TapToSpeakMic(diameter: 44, glyphSize: 18, isRecording: true)
                .padding(30)
        }
    }

    /// The meter, at the level the goldens pin. Its shape is the whole point —
    /// a pyramid that keeps a circle at each end however loud it gets — so a
    /// golden that loses the taper or the round ends is a real regression.
    func testRecordingMeter() throws {
        try snapshot("recording-meter", width: 200) {
            RecordingTrace(color: Tokens.textPrimary, active: false, levelOverride: 0.62)
                .padding(20)
        }
    }


    // MARK: - Dynamic Type (0060 phase 0 moved the intercept onto text styles)

    /// The intercept's headline and actions at the largest non-accessibility
    /// size and at the first accessibility size. These goldens are the
    /// regression guard for the reflow the type migration introduced.
    func testActionStackAtXXL() throws {
        try snapshot("action-stack-xxl", width: 390, type: .xxLarge) {
            ActionStack {
                SecondaryAction("See your Reddit mirror") {}
                PrimaryAction("Open Reddit") {}
            }
        }
    }

    /// The buttons keep their height at every size, so at the largest one their
    /// titles shrink instead of being cut off (0094). The longest two that have no
    /// app's name in them, and the one with a glyph.
    func testActionStackAtTheLargestSize() throws {
        try snapshot("action-stack-ax5", width: 390, type: .accessibility5) {
            ActionStack {
                SecondaryAction("Connect it to an app") {}
                PrimaryAction("I'm Reaching for It") {}
                PrimaryAction("Write a Reflection", systemImage: "square.and.pencil") {}
            }
        }
    }

    /// The drawer's height is what can swallow a chip, and large type is where
    /// it would. `@ScaledMetric` grows it with the type, and it grows further
    /// where its script needs more (0094).
    func testGuidedDrawerAtAccessibilityMedium() throws {
        var answers = GuidedAnswers()
        answers.choose(1)
        return try snapshot("guided-drawer-a11y", width: 390, height: 560,
                            type: .accessibility1) {
            GuidedDrawer(appName: "Twitter", answers: answers,
                         onChoose: { _ in }, onBack: {}, onDismiss: {})
        }
    }

    /// No higher than the phone, a small one here, so Back and the question are
    /// on it. The chips it has no room for are a scroll away (0094).
    func testGuidedDrawerAtTheLargestSize() throws {
        try snapshot("guided-drawer-notification-ax5", width: 375, height: 647,
                     type: .accessibility5) {
            GuidedDrawer(appName: "Instagram",
                         answers: GuidedAnswers(script: GuidedScript.fromNotification),
                         onChoose: { _ in }, onBack: {}, onDismiss: {})
        }
    }

    func testStatHeadlineAtAccessibilityMedium() throws {
        try snapshot("stat-headline-a11y", width: 390, type: .accessibility1) {
            StatHeadline("You've reached for Reddit 14 times today.")
                .padding(Tokens.gutter)
        }
    }

    /// 0094 — what the cooldown is made of, at large text. All three failures
    /// this pins were seen: a length cut to "3 h…", a button that read "Turn on
    /// notificatio…", and then one whose words spilled out of its outline.
    func testTheCooldownsPiecesAtAccessibilityLarge() throws {
        try snapshot("cooldown-a11y", width: 390, type: .accessibility2) {
            VStack(spacing: Tokens.Space.m) {
                CooldownCard(app: "Instagram", length: .oneHour, notifies: false, asked: true)
                Card {
                    SettingRow(title: CooldownPhrase.sameAsOthers,
                               value: CooldownPhrase.label(.oneHour), accessory: .checkmark)
                    CardDivider(inset: Tokens.Space.m)
                    SettingRow(title: "YouTube", value: CooldownPhrase.label(.threeHours))
                }
                SandNote(text: CooldownPhrase.offer(asked: false),
                         action: CooldownPhrase.offerAction(asked: false)) {}
            }
            .padding(Tokens.gutter)
        }
    }

    // MARK: - Harness

    /// The OS the goldens were recorded against. Text rasterization differs
    /// between runtimes — measured, not assumed: replaying iOS 26 goldens on
    /// iOS 18.1 drifts ~0.6% of pixels on text-heavy cases, enough to fail a
    /// tight comparison while being nothing at all like a real change (the
    /// render-path switch that recorded these moved 40-60%).
    ///
    /// So the suite pins itself rather than widening the tolerance until
    /// cross-OS noise fits: on any other major version it SKIPS, visibly.
    /// CI picks whatever iPhone the runner image happens to have, so without
    /// this the pixel suite would be a coin flip. Re-record (and bump this)
    /// when the project moves to a new simulator baseline.
    private static let goldenMajorOS = 26

    /// Renders the case in both appearances against its own golden. Both
    /// passes always run: a light-mode failure must not hide a dark one.
    private func snapshot<V: View>(_ name: String, width: CGFloat,
                                   height: CGFloat? = nil,
                                   type: DynamicTypeSize = .large,
                                   @ViewBuilder _ content: @escaping () -> V) throws {
        let os = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        try XCTSkipUnless(os == Self.goldenMajorOS, """
            snapshot goldens are recorded on iOS \(Self.goldenMajorOS); \
            this runtime is iOS \(os). Skipped rather than compared, because \
            text rasterization is not portable across runtimes.
            """)

        var failures: [Error] = []
        for (suffix, scheme) in [("", ColorScheme.light), ("-dark", .dark)] {
            do {
                try one(name + suffix, scheme: scheme, width: width,
                        height: height, type: type, content)
            } catch {
                failures.append(error)
            }
        }
        if let first = failures.first { throw first }
    }

    private func one<V: View>(_ name: String, scheme: ColorScheme, width: CGFloat,
                              height: CGFloat?, type: DynamicTypeSize,
                              @ViewBuilder _ content: () -> V) throws {
        // Deterministic ground and appearance: every component sits on the
        // token surface, pinned to one scheme and (by default) .large type
        // like a device at default settings. `height` pins scrolling content
        // to a viewport.
        //
        // `.environment(\.colorScheme,)` alone does NOT reach the trait
        // collection that resolves a dynamic UIColor, so under ImageRenderer
        // every token came out light. `overrideUserInterfaceStyle` on the
        // hosting view is what actually flips them; the environment value is
        // still set so SwiftUI's own semantic styles agree with it.
        //
        // The ground is a `.background`, not a ZStack layer: a Color is
        // infinitely flexible and would otherwise drive the measured height.
        // A nil height hugs the content; a set one pins it to the top of a
        // viewport (so a scrolling screen renders from its first line rather
        // than centred in the frame).
        let view = content()
            .frame(width: width, height: height, alignment: .top)
            .background(Tokens.surface)
            .environment(\.colorScheme, scheme)
            .dynamicTypeSize(type)

        let host = UIHostingController(rootView: view)
        host.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        host.view.backgroundColor = .clear
        // No safe area: a golden is the component, not a device screen.
        host.safeAreaRegions = []

        let fitted = host.sizeThatFits(in: CGSize(width: width,
                                                  height: .greatestFiniteMagnitude))
        host.view.frame = CGRect(x: 0, y: 0, width: width, height: height ?? fitted.height)
        host.view.layoutIfNeeded()

        // A real window: SwiftUI commits a hosting view's content on being
        // added to one, and both `layer.render` (blank) and an unhosted
        // `drawHierarchy` are unreliable without it.
        let window = UIWindow(frame: host.view.bounds)
        window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        defer { window.isHidden = true; window.rootViewController = nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let png = UIGraphicsImageRenderer(size: host.view.bounds.size, format: format)
            .pngData { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }

        let url = Self.goldensDir.appendingPathComponent("\(name).png")
        let record = ProcessInfo.processInfo.environment["RECORD_SNAPSHOTS"] == "1"
        guard !record, FileManager.default.fileExists(atPath: url.path) else {
            try FileManager.default.createDirectory(at: Self.goldensDir,
                                                    withIntermediateDirectories: true)
            try png.write(to: url)
            if record { return }
            XCTFail("\(name): no golden existed; recorded one. Re-run to compare.")
            return
        }

        let golden = try Data(contentsOf: url)
        if let mismatch = Self.compare(png, golden) {
            // Write the failing render next to the golden for eyeballing.
            let failed = Self.goldensDir.appendingPathComponent("\(name).failed.png")
            try? png.write(to: failed)
            XCTFail("\(name): \(mismatch). Failing render at \(failed.path); "
                    + "re-record with TEST_RUNNER_RECORD_SNAPSHOTS=1 if intended.")
        }
    }

    private static let goldensDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("ComponentSnapshots")

    /// The share of pixels allowed to differ. Tight on purpose: the runtime
    /// is pinned above, so same-runtime renders are essentially identical and
    /// this only has to absorb GPU jitter. It used to be 0.5%, which was
    /// simultaneously too loose and too tight — a hairline colour regression
    /// on the tall home golden is only ~0.26% of its pixels and would have
    /// hidden under it, while cross-OS text noise sat just above it.
    private static let pixelTolerance = 0.0005   // 0.05%

    /// nil when the images match; otherwise a human-readable reason.
    /// Byte-equal short-circuits; otherwise decode and compare pixels.
    private static func compare(_ current: Data, _ golden: Data) -> String? {
        if current == golden { return nil }
        guard let a = rgba(current), let b = rgba(golden) else {
            return "could not decode one of the images"
        }
        guard a.width == b.width, a.height == b.height else {
            return "size changed: \(b.width)x\(b.height) -> \(a.width)x\(a.height)"
        }
        var differing = 0
        for i in stride(from: 0, to: a.pixels.count, by: 4) {
            for c in 0..<4 where abs(Int(a.pixels[i + c]) - Int(b.pixels[i + c])) > 4 {
                differing += 1; break
            }
        }
        let total = a.pixels.count / 4
        let limit = Int(Double(total) * pixelTolerance)
        guard differing > limit else { return nil }
        return "\(differing) of \(total) pixels differ (allowed \(limit))"
    }

    private static func rgba(_ data: Data) -> (width: Int, height: Int, pixels: [UInt8])? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (w, h, pixels)
    }
}
#endif

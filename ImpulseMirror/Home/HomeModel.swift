import Foundation

/// What the home is showing (0082 finding 3: the app has exactly two modes,
/// and the state machine is the app). Derived, never stored: the `Study` row
/// is the resume point, and this enum is just its reading for the screen —
/// so force-quit anywhere lands back on the same home by construction.
///
/// Pure over injected `now`/`calendar` (the `MirrorStats` discipline) so
/// every branch is testable without waiting for day 7.
enum HomeMode: Equatable {
    /// No live study: the archive, the sample report, and the doors
    /// (0082's browse mode). NOTHING logs in this mode — that is the seams'
    /// contract (`StudyStore.seamAdmits`), not the home's, but the home is
    /// its face.
    case browse
    /// purchased or configured: paid, automation not yet verified. The one
    /// card is the way back into the funnel's walk — a $14.99 credit must
    /// never strand (0082).
    case awaitingSetup(appName: String)
    /// Day 1–7 of the watched week.
    case running(appName: String, dayNumber: Int)
    /// Day 7 passed, closing survey not yet finished: the closing door.
    case closingDue(appName: String)
    /// Closing finished, report not yet on disk (desk down, wake pending):
    /// a quiet line, never a spinner — the wake retries on its own.
    case buildingReport(appName: String)

    /// The reading. `hasReport` is whether `StudyReportStore` already holds
    /// this study's report — `closingDue` with a finished survey stays
    /// "building" until the wake lands it.
    @MainActor
    static func derive(live study: Study?,
                       now: Date = Date(),
                       calendar: Calendar = .current) -> HomeMode {
        guard let study else { return .browse }
        let app = study.target?.displayName ?? "your app"
        switch study.stateKind {
        case .purchased, .configured:
            return .awaitingSetup(appName: app)
        case .active:
            guard let startsAt = study.startsAt else { return .awaitingSetup(appName: app) }
            return .running(appName: app,
                            dayNumber: dayNumber(startsAt: startsAt, now: now,
                                                 calendar: calendar))
        case .closingDue:
            return study.closingSurvey == nil
                ? .closingDue(appName: app)
                : .buildingReport(appName: app)
        default:
            // reportReady/archived are not live states; `StudyStore.activeStudy`
            // never returns them. An unknown state degrades to browse.
            return .browse
        }
    }

    /// 1-based day inside the week, clamped to 1...7: the verification-day
    /// reach is "Day 1", day 7's last evening is "Day 7", and a clock skew
    /// can never print "Day 0" or "Day 9".
    static func dayNumber(startsAt: Date, now: Date,
                          calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: startsAt),
            to: calendar.startOfDay(for: now)).day ?? 0
        return min(max(days + 1, 1), 7)
    }
}

/// A study as the home holds it: plain data, re-fetched at the moment the
/// home acts — the home reads the store by hand and refreshes on foreground
/// and navigation, never through a live `@Query` that a pushed child could
/// deadlock against (0037).
struct StudySummary: Identifiable, Equatable {
    let id: UUID
    let appName: String
    let targetId: UUID?
    let startsAt: Date?

    @MainActor
    init(_ study: Study) {
        id = study.id
        appName = study.target?.displayName ?? "your app"
        targetId = study.target?.id
        startsAt = study.startsAt
    }
}

/// The home's copy, in one place so the dashboard, the complete card, and
/// their tests cannot drift. No em dashes in user copy (repo law).
enum HomePhrase {
    /// The dashboard's day line: "Day 3 of 7".
    static func dayLabel(_ dayNumber: Int) -> String { "Day \(dayNumber) of 7" }

    /// The dashboard's headline for today's count, in the mirror's own voice.
    static func todayHeadline(count: Int, appName: String) -> String {
        guard count > 0 else { return "You haven't reached for \(appName) today." }
        let times = count == 1 ? "once" : "\(count) times"
        return "You reached for \(appName) \(times) today."
    }

    /// The closing door's line: the week is over, the sort is waiting.
    static func closingLine(appName: String) -> String {
        "Your week with \(appName) is complete. A few closing questions build your report."
    }

    /// The quiet building line (closing done, report not yet written).
    static func buildingLine(appName: String) -> String {
        "Your \(appName) report is being built. It will appear here."
    }

    /// The awaiting-setup card: paid, automation unverified.
    static func setupLine(appName: String) -> String {
        "Your \(appName) study is paid for. Finish the automation setup to begin day 1."
    }

    /// The study-complete card (0082 finding 2): the ONLY place the dead
    /// automation is mentioned. The pass-through is the message everywhere
    /// else.
    static func completeTitle(appName: String) -> String {
        "Your \(appName) study is complete"
    }

    static func completeBody(appName: String) -> String {
        "The mirror is down. Opening \(appName) now passes straight through, "
            + "and nothing more is recorded."
    }

    /// The optional how-to-remove line (0082's option C, demoted to a
    /// footnote for people who are done): factual, never homework.
    static let removeAutomationNote =
        "Done mirroring? You can delete the automation any time in the "
        + "Shortcuts app, under Automation."

    /// An archived study's row detail: "Instagram · week of Aug 17".
    static func archiveDetail(startsAt: Date?, calendar: Calendar = .current) -> String {
        guard let startsAt else { return "Report" }
        let day = startsAt.formatted(.dateTime.month(.abbreviated).day())
        return "Week of \(day)"
    }
}

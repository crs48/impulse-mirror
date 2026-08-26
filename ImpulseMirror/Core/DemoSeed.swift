import Foundation
import SwiftData

/// Seeds plausible demo data so the mirror (heatmap + sparklines) can be captured
/// for screenshots / marketing. Only invoked from a DEBUG launch argument.
enum DemoSeed {
    // Two distinct voice profiles, so the two seeded apps read differently.
    private static let boredProfile = [
        "Bored", "Bored", "Bored",
        "Just a habit", "Just a habit",
        "Looking something up",
        "Avoiding something",
        "Lonely",
    ]
    private static let notificationProfile = [
        "Got a notification", "Got a notification", "Got a notification",
        "Taking a break", "Taking a break",
        "Haven't checked in a while",
        "Bored",
    ]

    @MainActor
    static func seedMirror(_ ctx: ModelContext) {
        let targets = (try? ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        guard let first = targets.first else { return }
        seed(first, profile: boredProfile, ctx: ctx)
        if targets.count > 1 { seed(targets[1], profile: notificationProfile, ctx: ctx) }
        try? ctx.save()
    }

    private static let seedSurface = Surface.demoSeed.rawValue   // sentinel so we never seed over real reaches

    // MARK: - The narrative day (0082 screen 1e; 0083 WP8)

    /// One moment of the funnel's hypothetical day.
    struct DemoMoment: Equatable {
        let time: String
        let caption: String
        /// The day's open question ("? · tonight") — drawn faded, never
        /// counted as a happened moment by anything but the headline's total.
        let pending: Bool
    }

    /// The count screen's four-moment day (1e), owned HERE so the funnel,
    /// the fixture narrative (0081's dense Instagram week — 2:47 PM is that
    /// week's mid-afternoon reach), and any lab preview tell one story.
    /// The 1e headline's "4 times" is `demoDay.count` — copy and cards
    /// cannot drift.
    static let demoDay: [DemoMoment] = [
        DemoMoment(time: "8:14 AM", caption: "waking up", pending: false),
        DemoMoment(time: "12:36 PM", caption: "lunch", pending: false),
        DemoMoment(time: "2:47 PM", caption: "just now", pending: false),
        DemoMoment(time: "?", caption: "tonight", pending: true),
    ]

    // MARK: - The demo study (gate D4, 0083 WP5)

    /// The demo study's fixed identity — idempotency keys on it, and a fixed
    /// UUID means re-seeding can never mint a second demo row.
    static let demoStudyId = UUID(uuidString: "00000000-0000-4000-9D00-000000000001")!

    /// Mint a completed study — `reportReady`, with a report rendered from the
    /// dense fixture narrative (the 0081 week the funnel, fixtures, and lab
    /// previews all tell) — so gate D4's pre-seeded demo has something real to
    /// open. Kept deliberately minimal (WP8 polishes): a `Target`, a `Study`
    /// row with NO `purchaseTxnId` (so tier selection never mistakes the demo
    /// for a sale), and the rendered report in `StudyReportStore`.
    ///
    /// Gating matches the file's standing pattern: compiled everywhere,
    /// invoked only from a DEBUG launch argument today; the ProBeta-code door
    /// for App Review is WP8's to wire. Two guards make it safe to call
    /// blind: it refuses while a real study is live (a demo must never shadow
    /// $14.99), and it no-ops once the demo row exists. Note the one real
    /// side effect on a dev device: any `Study` row ends the transitional
    /// seam fallthrough (`StudyStore.seamAdmits`), so mirrors on a demo-
    /// seeded device stop logging outside studies — which is v2's shipping
    /// behavior, not a bug.
    @MainActor
    static func seedDemoStudy(_ ctx: ModelContext,
                              reports: StudyReportStore = .shared,
                              packs: StudyPackLibrary? = .bundled) {
        let demoId = demoStudyId
        let existing = (try? ctx.fetchCount(FetchDescriptor<Study>(
            predicate: #Predicate { $0.id == demoId }))) ?? 0
        guard existing == 0 else { return }
        guard !StudyStore(context: ctx).hasActiveStudy else { return }

        guard let packs,
              let week = try? packs.fixtureWeek("week_instagram_dense.json"),
              let templates = try? packs.templates()
        else { return }
        let pack = try? packs.resolvePack(id: week.study.packId,
                                          appName: week.study.appName)

        let report = StudyRenderer.render(week: week, templates: templates,
                                          sharperQuestions: pack?.sharperQuestions ?? [:])

        // The fixture's own window, parsed in the study calendar; endsAt is
        // the half-open instant after the last covered day.
        func day(_ s: String) -> Date? {
            let p = s.split(separator: "-").compactMap { Int($0) }
            guard p.count == 3 else { return nil }
            return StudyFormat.calendar.date(from: DateComponents(
                year: p[0], month: p[1], day: p[2]))
        }
        let startsAt = day(week.study.startsOn)
        let endsAt = day(week.study.endsOn).flatMap {
            StudyFormat.calendar.date(byAdding: .day, value: 1, to: $0)
        }

        let target = (try? ctx.fetch(FetchDescriptor<Target>()))?
            .first { $0.displayName == week.study.appName }
            ?? {
                let minted = Target(displayName: week.study.appName,
                                    urlScheme: "instagram://")
                ctx.insert(minted)
                return minted
            }()

        let study = Study(packId: week.study.packId,
                          startsAt: startsAt, endsAt: endsAt,
                          state: .reportReady,
                          weekIndex: week.study.weekIndex)
        study.id = demoId
        ctx.insert(study)
        study.target = target
        try? ctx.save()

        try? reports.save(StoredStudyReport(studyId: demoId,
                                            generatedAt: Date(),
                                            report: report))
    }

    /// Seed ~12 weeks of weighted reaches for one target. Idempotent per target,
    /// keyed on the sentinel surface so a real user's early reaches are never
    /// buried under synthetic data.
    @MainActor
    private static func seed(_ target: Target, profile: [String], ctx: ModelContext) {
        let id = target.id
        let sentinel = seedSurface
        let alreadySeeded = (try? ctx.fetch(FetchDescriptor<Reach>(
            predicate: #Predicate { $0.target?.id == id && $0.surface == sentinel })))?.isEmpty == false
        guard !alreadySeeded else { return }

        let cal = Calendar.current
        var rng = SystemRandomNumberGenerator()
        for dayOffset in 0..<84 {
            let reachesToday = Int.random(in: 0...5, using: &rng)
            for _ in 0..<reachesToday {
                let words = profile.randomElement(using: &rng)!
                let day = cal.date(byAdding: .day, value: -dayOffset, to: Date())!
                let started = day.addingTimeInterval(Double(Int.random(in: 0...80_000, using: &rng)))
                // Each synthetic reach is an interception with words (0045/0054).
                let reach = Reach(target: target, at: started, surface: seedSurface,
                                  intercepted: true, reflection: words, inputMethod: InputMethod.typed.rawValue)
                ctx.insert(reach)
            }
        }
    }
}

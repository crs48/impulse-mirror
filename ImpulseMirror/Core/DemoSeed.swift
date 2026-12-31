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

    /// How long ago the seeded mirrors were added: longer than anything here
    /// reaches back.
    static let watchedDays = 430

    /// - Parameter days: how far back the history goes, about twelve weeks unless
    ///   somebody asks for more.
    @MainActor
    static func seedMirror(_ ctx: ModelContext, days: Int = 84) {
        let targets = (try? ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        guard let first = targets.first else { return }
        seed(first, profile: boredProfile, days: days, ctx: ctx)
        if targets.count > 1 { seed(targets[1], profile: notificationProfile, days: days, ctx: ctx) }
        try? ctx.save()
    }

    /// `seedMirror` over fourteen months, plus what the Overview has to get right
    /// and a random history never happens to hold (0094): an hour well past the
    /// dot plot's eight, evenings that stand out for one of the apps, notes
    /// written after closing, and an app whose mirror was removed five weeks ago.
    @MainActor
    static func seedOverview(_ ctx: ModelContext) {
        seedMirror(ctx, days: watchedDays - 4)
        let targets = (try? ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        guard let first = targets.first, !targets.contains(where: { !$0.isTracked }) else { return }

        let cal = Calendar.current
        func at(_ daysAgo: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = cal.date(byAdding: .day, value: -daysAgo, to: Date())!
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }
        for minute in stride(from: 1, to: 57, by: 4) {
            ctx.insert(Reach(target: first, at: at(1, 14, minute), surface: seedSurface, intercepted: true))
        }
        if targets.count > 1 {
            for daysAgo in 0..<(watchedDays - 4) where daysAgo % 3 != 0 {
                ctx.insert(Reach(target: targets[1], at: at(daysAgo, 21 + daysAgo % 2, daysAgo % 60),
                                 surface: seedSurface, intercepted: true))
            }
        }
        for (daysAgo, note) in [(1, "Longer than I meant to"), (3, "Fine, I was waiting for a bus"),
                                (9, "Nothing was new")] {
            ctx.insert(Reach(target: first, at: at(daysAgo, 20, 15), surface: Surface.closeIntent.rawValue,
                             intercepted: true, reflection: note, inputMethod: InputMethod.typed.rawValue))
        }

        guard let entry = SchemeRegistry.known.first(where: { $0.name == "Reddit" }) else { return }
        let removed = Target(displayName: entry.name, urlScheme: entry.scheme, sfSymbol: entry.symbol,
                             catalogKey: entry.key, isTracked: false, sortOrder: targets.count)
        ctx.insert(removed)
        removed.beginObserving(at: at(90, 9, 0), in: ctx)
        removed.endObserving(at: at(35, 18, 0))
        for daysAgo in stride(from: 88, to: 36, by: -2) {
            for hour in [8, 13, 22] {
                ctx.insert(Reach(target: removed, at: at(daysAgo, hour, daysAgo % 60), surface: seedSurface,
                                 intercepted: true, reflection: hour == 22 ? "Could not sleep" : nil))
            }
        }
        try? ctx.save()
    }

    private static let seedSurface = Surface.demoSeed.rawValue   // sentinel so we never seed over real reaches

    /// Seed weighted reaches for one target. Idempotent per target,
    /// keyed on the sentinel surface so a real user's early reaches are never
    /// buried under synthetic data.
    @MainActor
    private static func seed(_ target: Target, profile: [String], days: Int, ctx: ModelContext) {
        let id = target.id
        let sentinel = seedSurface
        let alreadySeeded = (try? ctx.fetch(FetchDescriptor<Reach>(
            predicate: #Predicate { $0.target?.id == id && $0.surface == sentinel })))?.isEmpty == false
        guard !alreadySeeded else { return }

        let cal = Calendar.current
        var rng = SystemRandomNumberGenerator()
        for dayOffset in 0..<days {
            let reachesToday = Int.random(in: 0...5, using: &rng)
            for _ in 0..<reachesToday {
                let words = profile.randomElement(using: &rng)!
                let day = cal.date(byAdding: .day, value: -dayOffset, to: Date())!
                let started = day.addingTimeInterval(Double(Int.random(in: 0...80_000, using: &rng)))
                // Nobody has reached for anything tomorrow (0094): the Overview
                // draws the rest of the week, and would have drawn these on it.
                guard started <= Date() else { continue }
                // Each synthetic reach is an interception with words (0045/0054).
                let reach = Reach(target: target, at: started, surface: seedSurface,
                                  intercepted: true, reflection: words, inputMethod: InputMethod.typed.rawValue)
                ctx.insert(reach)
            }
        }
    }
}

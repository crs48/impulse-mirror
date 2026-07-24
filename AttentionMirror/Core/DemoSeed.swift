import Foundation
import SwiftData

/// Seeds plausible demo data so the mirror (heatmap + sparklines) can be captured
/// for screenshots / marketing. Only invoked from a DEBUG launch argument.
enum DemoSeed {
    // The first target leans "bored"; the second leans "notification"/"break", so
    // per-app reason ranking (0019) is visibly different between apps.
    private static let boredProfile: [(String, String)] = [
        ("Bored", "bored"), ("Bored", "bored"), ("Bored", "bored"),
        ("Just a habit", "habit"), ("Just a habit", "habit"),
        ("Looking something up", "seeking"),
        ("Avoiding something", "avoidance"),
        ("Lonely", "lonely"),
    ]
    private static let notificationProfile: [(String, String)] = [
        ("Got a notification", "notification"), ("Got a notification", "notification"),
        ("Got a notification", "notification"),
        ("Taking a break", "break"), ("Taking a break", "break"),
        ("Haven't checked in a while", "checking"),
        ("Bored", "bored"),
    ]

    @MainActor
    static func seedMirror(_ ctx: ModelContext) {
        let targets = (try? ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        guard let first = targets.first else { return }
        seed(first, profile: boredProfile, ctx: ctx)
        if targets.count > 1 { seed(targets[1], profile: notificationProfile, ctx: ctx) }
        try? ctx.save()
    }

    private static let seedSurface = "demoSeed"   // sentinel so we never seed over real attempts

    /// Seed ~12 weeks of weighted attempts for one target. Idempotent per target,
    /// keyed on the sentinel surface so a real user's early attempts are never
    /// buried under synthetic data.
    @MainActor
    private static func seed(_ target: Target, profile: [(String, String)], ctx: ModelContext) {
        let id = target.id
        let sentinel = seedSurface
        let alreadySeeded = (try? ctx.fetch(FetchDescriptor<Attempt>(
            predicate: #Predicate { $0.target?.id == id && $0.surface == sentinel })))?.isEmpty == false
        guard !alreadySeeded else { return }

        let cal = Calendar.current
        var rng = SystemRandomNumberGenerator()
        for dayOffset in 0..<84 {
            let opensToday = Int.random(in: 0...5, using: &rng)
            for _ in 0..<opensToday {
                let r = profile.randomElement(using: &rng)!
                let opened = Int.random(in: 0...4, using: &rng) > 0   // ~80% confirmed opens
                let day = cal.date(byAdding: .day, value: -dayOffset, to: Date())!
                let started = day.addingTimeInterval(Double(Int.random(in: 0...80_000, using: &rng)))
                // 0044: each synthetic reach is an interception; the "opened" ones get
                // a resolving cooldown open a few seconds later.
                let reach = Attempt(target: target, reasonLabel: r.0, canonicalKey: r.1,
                                    outcome: Outcome.interception, startedAt: started, surface: seedSurface)
                ctx.insert(reach)
                if opened {
                    ctx.insert(Attempt(target: target, reasonLabel: nil, canonicalKey: nil,
                                       outcome: Outcome.cooldown, resolvesId: reach.id,
                                       startedAt: started.addingTimeInterval(3), surface: seedSurface))
                }
            }
        }
    }
}

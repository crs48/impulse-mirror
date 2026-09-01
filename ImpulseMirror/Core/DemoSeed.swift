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

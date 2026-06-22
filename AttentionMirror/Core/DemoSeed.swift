import Foundation
import SwiftData

/// Seeds plausible demo data so the mirror (heatmap + sparklines) can be captured
/// for screenshots / marketing. Only invoked from a DEBUG launch argument.
enum DemoSeed {
    @MainActor
    static func seedMirror(_ ctx: ModelContext) {
        let targets = (try? ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        guard let target = targets.first else { return }
        // Idempotent: don't re-seed if data already exists.
        let existing = (try? ctx.fetch(FetchDescriptor<Attempt>()))?.count ?? 0
        guard existing < 5 else { return }

        // Weighted so a clear "top reason" and a few trailing ones emerge.
        let reasons: [(String, String)] = [
            ("Bored", "bored"), ("Bored", "bored"), ("Bored", "bored"),
            ("Just a habit", "habit"), ("Just a habit", "habit"),
            ("Looking something up", "seeking"),
            ("Avoiding something", "avoidance"),
            ("Lonely", "lonely"),
        ]
        let cal = Calendar.current
        var rng = SystemRandomNumberGenerator()

        for dayOffset in 0..<84 {
            let opensToday = Int.random(in: 0...5, using: &rng)
            for _ in 0..<opensToday {
                let r = reasons.randomElement(using: &rng)!
                let opened = Int.random(in: 0...4, using: &rng) > 0   // ~80% confirmed opens
                let day = cal.date(byAdding: .day, value: -dayOffset, to: Date())!
                let started = day.addingTimeInterval(Double(Int.random(in: 0...80_000, using: &rng)))
                ctx.insert(Attempt(
                    target: target, reasonId: nil, reasonLabel: r.0, canonicalKey: r.1,
                    outcome: opened ? Outcome.opened : Outcome.attempted,
                    startedAt: started, secondsToDecide: Double.random(in: 1...8, using: &rng),
                    surface: "appIntent"
                ))
            }
        }
        try? ctx.save()
    }
}

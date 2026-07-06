import Foundation
import SwiftData

/// First-run seeding: a small, deliberately short set of reasons
/// (0003's choice-overload caution → keep the fast path small).
enum SeedData {
    // (label, canonicalKey) — canonical keys let the mirror aggregate (0003).
    static let reasons: [(String, String)] = [
        ("Got a notification", "notification"),
        ("Taking a break", "break"),
        ("Haven't checked in a while", "checking"),
        ("Looking for something specific", "seeking"),
        ("Bored", "bored"),
        ("Idk", "other"),
    ]

    /// No starter targets (0031): nothing is set up from the get-go, so "tracked"
    /// always means an app the user deliberately added (which then has a generated
    /// per-app action). Onboarding adds the first app through the same flow as any
    /// later app. Only the reasons are seeded.
    @MainActor
    static func installIfNeeded(_ ctx: ModelContext) {
        let reasonsEmpty = ((try? ctx.fetch(FetchDescriptor<Reason>()))?.isEmpty) ?? true
        if reasonsEmpty {
            for (i, r) in reasons.enumerated() {
                ctx.insert(Reason(label: r.0, canonicalKey: r.1, sortOrder: i))
            }
            try? ctx.save()
        }
    }
}

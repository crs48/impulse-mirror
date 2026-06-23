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

    /// A couple of starter targets so the first run isn't empty (0009: seed 1–2
    /// targets to keep onboarding fast). Users can delete or add more.
    static let starterTargets = ["Instagram", "YouTube"]

    @MainActor
    static func installIfNeeded(_ ctx: ModelContext) {
        let reasonsEmpty = ((try? ctx.fetch(FetchDescriptor<Reason>()))?.isEmpty) ?? true
        if reasonsEmpty {
            for (i, r) in reasons.enumerated() {
                ctx.insert(Reason(label: r.0, canonicalKey: r.1, sortOrder: i))
            }
        }

        let targetsEmpty = ((try? ctx.fetch(FetchDescriptor<Target>()))?.isEmpty) ?? true
        if targetsEmpty {
            for (i, name) in starterTargets.enumerated() {
                if let entry = SchemeRegistry.known.first(where: { $0.name == name }) {
                    ctx.insert(Target(displayName: entry.name,
                                      urlScheme: entry.scheme,
                                      sfSymbol: entry.symbol,
                                      sortOrder: i))
                }
            }
        }

        try? ctx.save()
    }
}

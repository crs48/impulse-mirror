import Foundation
import SwiftData

/// A playful, non-judgmental identity label derived from your reason mix (0007).
/// Computed entirely on-device; **sensitive targets are excluded by construction**.
struct Archetype: Equatable {
    let title: String
    let blurb: String
    let symbol: String
    let topReasonLabel: String
    let totalOpens: Int
}

enum ArchetypeEngine {
    @MainActor
    static func compute(in ctx: ModelContext) -> Archetype {
        let attempts = (try? ctx.fetch(FetchDescriptor<Attempt>())) ?? []
        // Opened, non-sensitive only (0002 hard gate).
        let opens = attempts.filter { $0.outcome == Outcome.opened && !($0.target?.isSensitive ?? false) }
        let counts = Dictionary(grouping: opens, by: { $0.canonicalKey ?? "other" }).mapValues(\.count)
        let top = counts.max { $0.value < $1.value }?.key ?? "other"
        return archetype(forCanonical: top, totalOpens: opens.count)
    }

    static func archetype(forCanonical key: String, totalOpens: Int) -> Archetype {
        let label = CanonicalReason.named(key).label
        let (title, blurb, symbol): (String, String, String) = {
            switch key {
            case "bored":     return ("The Boredom-Filler", "You reach for your apps to fill the quiet moments.", "zzz")
            case "seeking":   return ("The Researcher", "You open apps with a mission — there's something to find.", "magnifyingglass")
            case "habit":     return ("The Autopilot", "Your thumb knows the way before your mind catches up.", "repeat")
            case "avoidance": return ("The Avoider", "Your apps are a doorway out of whatever you'd rather not face.", "arrow.uturn.left")
            case "lonely":    return ("The Reacher-Out", "You open apps to feel a little less alone.", "person")
            case "anxious":   return ("The Soother", "You scroll to take the edge off.", "wind")
            case "tired":     return ("The Midnight Scroller", "Your apps keep you company as the day winds down.", "moon")
            case "connect":   return ("The Connector", "You're here for the people.", "bubble.left.and.bubble.right")
            case "desire":    return ("The Intentional", "When you open an app, you mean to.", "checkmark")
            default:          return ("The Curious", "Your reasons are all your own.", "sparkles")
            }
        }()
        return Archetype(title: title, blurb: blurb, symbol: symbol, topReasonLabel: label, totalOpens: totalOpens)
    }
}

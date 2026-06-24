import Foundation
import SwiftData
import Observation

/// A ranked reason suggestion for the chat's chips (0019).
struct ReasonSuggestion: Identifiable, Hashable {
    let label: String
    let canonicalKey: String
    let weekCount: Int       // taps for THIS app in the last 7 days — the inline stat
    let score: Double        // frecency (+ prior, shrunk), for ordering
    var id: String { label }
}

/// Ranks the chat's reason chips **per app** from existing `Attempt` history
/// (0019). The signal is already logged — `target` + `reasonLabel` + `canonicalKey`
/// + `startedAt` — so this is a read, not a migration; it runs entirely on-device,
/// off the main actor, and reads no new tables.
///
/// Design (grounded in the exploration):
/// - **Frecency**, not raw frequency: a pick's weight decays with age (14-day
///   half-life) so suggestions track what you're doing *now*.
/// - **Confidence shrinkage**: a label with few picks is pulled toward the prior,
///   so a single stray pick on a new app doesn't leap to the top.
/// - **Global prior** (cross-app reason *mix*, by `canonicalKey` only — never by
///   label, so a sensitive-app custom phrase can't leak elsewhere) orders the
///   cold-start case; the seed order is the final tiebreak.
/// - **Custom promotion**: a non-seed label graduates into a chip after
///   `promoteThreshold` picks for that app.
/// - **Diversity**: at most `maxPerCanonical` near-duplicates in the visible set,
///   so the slots don't fill with three flavors of "bored".
enum ReasonSuggester {
    static let halfLifeDays = 14.0       // a pick 2 weeks ago ≈ half a pick today
    static let windowDays = 60           // history considered
    static let promoteThreshold = 3      // custom label → chip after N picks for this app
    static let confidenceK = 2.0         // shrinkage: low-evidence labels pull toward the prior
    static let priorStrength = 0.5       // how much the global prior nudges cold-start order
    static let maxPerCanonical = 2       // diversity cap in the visible set

    /// Ranked reasons for `targetId`. `seed` supplies always-eligible reasons and
    /// the cold-start tiebreak order. Returns at most `limit` suggestions.
    static func rank(targetId: UUID,
                     limit: Int,
                     seed: [(label: String, canonical: String)],
                     container: ModelContainer) async -> [ReasonSuggestion] {
        let now = Date()
        let cal = Calendar.current
        let weekAgo = cal.date(byAdding: .day, value: -7, to: now) ?? now
        let windowStart = cal.date(byAdding: .day, value: -windowDays, to: now) ?? now
        let halfLife = halfLifeDays
        let threshold = promoteThreshold
        let kConf = confidenceK
        let priorW = priorStrength
        let perCanonicalCap = maxPerCanonical

        return await Task.detached(priority: .userInitiated) {
            let ctx = ModelContext(container)
            // One windowed fetch; split into this-app (labels) vs everything (the prior).
            let all = (try? ctx.fetch(FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.startedAt >= windowStart }))) ?? []

            func decay(_ when: Date) -> Double {
                pow(0.5, max(0, now.timeIntervalSince(when) / 86_400) / halfLife)
            }

            struct Acc { var score = 0.0; var week = 0; var uses = 0; var canonical = "" }
            var perLabel: [String: Acc] = [:]
            var priorByCanonical: [String: Double] = [:]   // global mix, keys only
            var priorTotal = 0.0

            for a in all {
                let canonical = a.canonicalKey ?? "other"
                let w = decay(a.startedAt)
                priorByCanonical[canonical, default: 0] += w
                priorTotal += w
                guard a.target?.id == targetId, let label = a.reasonLabel else { continue }
                var acc = perLabel[label] ?? Acc()
                acc.score += w
                acc.uses += 1
                if a.startedAt >= weekAgo { acc.week += 1 }
                acc.canonical = canonical
                perLabel[label] = acc
            }

            func priorRate(_ canonical: String) -> Double {
                priorTotal > 0 ? (priorByCanonical[canonical] ?? 0) / priorTotal : 0
            }

            let seedLabels = Set(seed.map(\.label))
            var candidates: [ReasonSuggestion] = []

            // 1) Reasons with history for this app. Seed reasons always; customs gated
            //    by the promotion threshold. Low-evidence labels shrink toward the prior.
            for (label, acc) in perLabel {
                if !seedLabels.contains(label) && acc.uses < threshold { continue }
                let confidence = Double(acc.uses) / (Double(acc.uses) + kConf)
                let score = acc.score * confidence + priorW * priorRate(acc.canonical)
                candidates.append(.init(label: label, canonicalKey: acc.canonical,
                                        weekCount: acc.week, score: score))
            }
            // 2) Seed reasons with no history yet — ordered by the prior, then seed order.
            for (i, s) in seed.enumerated() where perLabel[s.label] == nil {
                let score = priorW * priorRate(s.canonical) - Double(i) * 1e-3
                candidates.append(.init(label: s.label, canonicalKey: s.canonical,
                                        weekCount: 0, score: score))
            }

            // Sort, diversify by canonical (≤ cap each), take the top `limit`.
            var perCanonical: [String: Int] = [:]
            var out: [ReasonSuggestion] = []
            for c in candidates.sorted(by: { $0.score > $1.score }) {
                let n = perCanonical[c.canonicalKey, default: 0]
                if n >= perCanonicalCap { continue }
                perCanonical[c.canonicalKey] = n + 1
                out.append(c)
                if out.count == limit { break }
            }
            return out
        }.value
    }
}

/// User-tunable personalization (0019). Default ON; mirrors `CheckInSettings`.
/// `rankSuggestions` reorders the chat's reason chips per-app; `showCounts`
/// governs the inline "· N this wk" stat. Both are honored live (@Observable).
@MainActor
@Observable
final class Personalization {
    static let shared = Personalization()

    private let rankKey = "personalize.rankSuggestions"
    private let countsKey = "personalize.showCounts"

    var rankSuggestions: Bool { didSet { UserDefaults.standard.set(rankSuggestions, forKey: rankKey) } }
    var showCounts: Bool { didSet { UserDefaults.standard.set(showCounts, forKey: countsKey) } }

    private init() {
        let d = UserDefaults.standard
        rankSuggestions = (d.object(forKey: rankKey) as? Bool) ?? true
        showCounts = (d.object(forKey: countsKey) as? Bool) ?? true
    }
}

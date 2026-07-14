import Foundation
import SwiftData
import Observation

/// A ranked reason suggestion for the chat's chips (0019).
struct ReasonSuggestion: Identifiable, Hashable {
    let label: String
    let canonicalKey: String
    let weekCount: Int       // taps for THIS app in the last 7 days — the inline stat
    let score: Double        // ranking key (this-week count, then recency)
    var id: String { label }
}

/// Ranks the chat's reason chips **per app** from existing `Attempt` history
/// (0019). The signal is already logged — `target` + `reasonLabel` + `canonicalKey`
/// + `startedAt` — so this is a read, not a migration; it runs entirely on-device,
/// off the main actor, and reads no new tables.
///
/// Design (revised after the 0019 review):
/// - **The displayed count drives the order.** Chips are ranked primarily by the
///   *this-week* count that the chip also shows, with recency-decayed frecency as a
///   tiebreak. So the visible number is always monotonic with position — a lower
///   chip can never show a higher count (which read as a sorting bug before).
/// - **Recency tiebreak** (14-day half-life) orders reasons with equal weekly
///   counts, and orders reasons with *no* activity this week by what's most recent.
/// - **Cold start**: a reason with no history at all is ordered by a global prior
///   (the cross-app reason *mix*, by `canonicalKey` only — never by label, so a
///   sensitive-app custom phrase can't leak elsewhere), then the seed order. These
///   always rank below any reason with real history.
/// - **Custom promotion**: a non-seed label graduates into a chip after
///   `promoteThreshold` picks for that app *and* at least one recent pick (stale
///   customs drop out). Labels are grouped case/space-insensitively so "so bored"
///   and "So bored" count as one.
/// - **Diversity**: at most `maxPerCanonical` near-duplicates per canonical in the
///   visible set — except the catch-all "other", whose members are genuinely
///   distinct reasons and are never collapsed.
enum ReasonSuggester {
    static let halfLifeDays = 14.0       // a pick 2 weeks ago ≈ half a pick today (tiebreak)
    static let windowDays = 60           // history considered
    static let promoteThreshold = 3      // custom label → chip after N picks for this app
    static let recentGateDays = 30       // …and at least one pick this recent (drop stale customs)
    static let priorStrength = 0.5       // cold-start nudge; < 1 so it never outranks real history
    static let maxPerCanonical = 2       // diversity cap in the visible set ("other" exempt)

    /// Ranked reasons for `targetId`. `seed` supplies always-eligible reasons and
    /// the cold-start tiebreak order. Returns at most `limit` suggestions, and
    /// never fewer than the seed set can fill (the seeds span distinct canonicals).
    static func rank(targetId: UUID,
                     limit: Int,
                     seed: [(label: String, canonical: String)],
                     container: ModelContainer) async -> [ReasonSuggestion] {
        let now = Date()
        let cal = Calendar.current
        let weekAgo = cal.date(byAdding: .day, value: -7, to: now) ?? now
        let recentAgo = cal.date(byAdding: .day, value: -recentGateDays, to: now) ?? now
        let windowStart = cal.date(byAdding: .day, value: -windowDays, to: now) ?? now
        let halfLife = halfLifeDays
        let threshold = promoteThreshold
        let priorW = priorStrength
        let perCanonicalCap = maxPerCanonical

        // Silent pass-throughs (paused / cooldown, 0035) carry no reason, so they
        // must not feed the ranking: they'd pile into the canonical prior's "other"
        // bucket and dilute the real reason mix. Excluded in the fetch so a long
        // pause's rows never load.
        let paused = Outcome.paused, cooldown = Outcome.cooldown

        return await Task.detached(priority: .userInitiated) {
            let ctx = ModelContext(container)
            // One windowed fetch; split into this-app (by label) vs everything (the prior).
            let all = (try? ctx.fetch(FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.startedAt >= windowStart && $0.outcome != paused && $0.outcome != cooldown }))) ?? []

            func decay(_ when: Date) -> Double {
                pow(0.5, max(0, now.timeIntervalSince(when) / 86_400) / halfLife)
            }

            struct Acc { var frecency = 0.0; var week = 0; var recent = 0; var uses = 0
                         var canonical = ""; var display = "" }
            var perKey: [String: Acc] = [:]          // grouped by normalized label key
            var priorByCanonical: [String: Double] = [:]   // global mix, canonical keys only
            var priorTotal = 0.0

            for a in all {
                let canonical = a.canonicalKey ?? "other"
                let w = decay(a.startedAt)
                priorByCanonical[canonical, default: 0] += w
                priorTotal += w
                guard a.target?.id == targetId, let raw = a.reasonLabel else { continue }
                let label = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !label.isEmpty else { continue }
                let key = label.lowercased()              // case/space-insensitive grouping
                var acc = perKey[key] ?? Acc()
                if acc.display.isEmpty { acc.display = label }   // first-seen casing
                acc.frecency += w
                acc.uses += 1
                if a.startedAt >= weekAgo { acc.week += 1 }
                if a.startedAt >= recentAgo { acc.recent += 1 }
                acc.canonical = canonical
                perKey[key] = acc
            }

            func priorRate(_ canonical: String) -> Double {
                priorTotal > 0 ? (priorByCanonical[canonical] ?? 0) / priorTotal : 0
            }

            // Seed lookup by normalized key → display casing, canonical, authored order.
            var seedByKey: [String: (label: String, canonical: String, order: Int)] = [:]
            for (i, s) in seed.enumerated() {
                let k = s.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                seedByKey[k] = (s.label, s.canonical, i)
            }

            var candidates: [(sug: ReasonSuggestion, order: Int)] = []

            // 1) Reasons with history for this app. Seed reasons are always eligible;
            //    customs are gated by the threshold AND a recent pick.
            for (key, acc) in perKey {
                let isSeed = seedByKey[key] != nil
                if !isSeed && (acc.uses < threshold || acc.recent == 0) { continue }
                let tie = acc.frecency / (acc.frecency + 1)        // (0,1): orders equal weekly counts
                let score = Double(acc.week) + tie                 // week is the primary, monotonic key
                let display = seedByKey[key]?.label ?? acc.display
                candidates.append((.init(label: display, canonicalKey: acc.canonical,
                                         weekCount: acc.week, score: score),
                                   seedByKey[key]?.order ?? Int.max))
            }
            // 2) Seed reasons with no history yet — cold start: prior, then seed order.
            //    `score < 1`, so these always rank below any reason with real history.
            for (key, s) in seedByKey where perKey[key] == nil {
                let score = priorW * priorRate(s.canonical) - Double(s.order) * 1e-3
                candidates.append((.init(label: s.label, canonicalKey: s.canonical,
                                         weekCount: 0, score: score), s.order))
            }

            // Deterministic sort (score, then seed order, then label), diversify by
            // canonical (≤ cap each; "other" exempt — distinct reasons, not duplicates),
            // take the top `limit`.
            let sorted = candidates.sorted {
                if $0.sug.score != $1.sug.score { return $0.sug.score > $1.sug.score }
                if $0.order != $1.order { return $0.order < $1.order }
                return $0.sug.label < $1.sug.label
            }
            var perCanonical: [String: Int] = [:]
            var out: [ReasonSuggestion] = []
            for c in sorted {
                let canon = c.sug.canonicalKey
                if canon != "other" {
                    let n = perCanonical[canon, default: 0]
                    if n >= perCanonicalCap { continue }
                    perCanonical[canon] = n + 1
                }
                out.append(c.sug)
                if out.count == limit { break }
            }
            return out
        }.value
    }
}

/// User-tunable personalization (0019). Default ON; mirrors `CheckInSettings`.
/// `rankSuggestions` reorders the chat's reason chips per-app; `showCounts`
/// governs the inline "· N this wk" stat. Changes take effect on the next
/// reflection (the chip order is fixed once per conversation for stability).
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

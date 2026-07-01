import Foundation

/// Picks which probes to weave into a session (0025) — the "different path every
/// time" engine. Beyond any probe nodes a tree authors, the scheduler fills a small
/// **interlude slot** after the reason is named with 0–N rotated probes, chosen by
/// **recency rotation** (don't repeat what you just asked), **context** (late night →
/// hydration/energy; mealtime → hunger), **opt-in packs**, and a **seeded shuffle**
/// so it varies session to session. Pure ranking — no model (μEMA: ask one tiny
/// thing, rotate).
enum ProbeScheduler {

    /// Returns up to `min(spice, 2)` probes to weave this session.
    static func weave(recentSignals: [StateSignal],
                      hour: Int,
                      optedPackIds: Set<String>,
                      spice: Int,
                      seed: UInt64) -> [Probe] {
        guard spice > 0 else { return [] }
        let recentKeys = Set(recentSignals.prefix(8).map(\.key))      // rotate away from these
        let ctx = contexts(hour: hour)

        func score(_ p: Probe) -> Double {
            guard p.interludeEligible else { return -1 }               // 0027 — tree-only widgets never weave
            guard optedPackIds.contains(p.packId) else { return -1 }   // opt-in only
            var s = p.weight
            if recentKeys.contains(p.signalKey) { s -= 1 }             // freshness
            if !p.contextHints.isDisjoint(with: ctx) { s += 1 }        // relevance
            return s
        }

        let eligible = ProbeCatalog.all.filter { score($0) >= 0 }
        guard !eligible.isEmpty else { return [] }
        // Rank, then seeded-shuffle the top band so the exact pick varies each visit.
        let ranked = eligible.sorted { score($0) > score($1) }
        let n = min(spice, 2)
        let band = Array(ranked.prefix(n + 2))
        return Array(seededShuffle(band, seed: seed).prefix(n))
    }

    private static func contexts(hour: Int) -> Set<Probe.Context> {
        var c: Set<Probe.Context> = []
        if hour >= 22 || hour < 6 { c.insert(.lateNight) }
        if (11...13).contains(hour) || (17...19).contains(hour) { c.insert(.mealtime) }
        return c
    }

    /// Deterministic shuffle from a seed (Fisher–Yates over an LCG) — same seed →
    /// same order, so a session is stable but visits differ.
    private static func seededShuffle<T>(_ items: [T], seed: UInt64) -> [T] {
        var a = items
        var state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
        func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state }
        guard a.count > 1 else { return a }
        for i in stride(from: a.count - 1, to: 0, by: -1) {
            let j = Int(next() % UInt64(i + 1))
            a.swapAt(i, j)
        }
        return a
    }
}

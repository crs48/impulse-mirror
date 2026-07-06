import Foundation

/// The runtime state a `DialogueNode.Guard` is evaluated against (0027) — the latest
/// value of each signal, the current hour, and a streak. Built by the view each turn
/// from the session's captured signals and passed to the engine, so a guarded
/// choice/route is only offered when its condition holds (a night-only branch, a
/// low-energy-only nudge). Unknown signals pass (never hide content for missing data);
/// `deepen` is always the unguarded floor, so a node can't dead-end.
struct GuardContext {
    var hour: Int
    var signals: [String: Double] = [:]
    var streak: Int = 0

    func value(for signal: String) -> Double? {
        switch signal {
        case "hour":   return Double(hour)
        case "streak": return Double(streak)
        default:       return signals[signal]
        }
    }

    func passes(_ g: DialogueNode.Guard) -> Bool {
        guard let v = value(for: g.signal) else { return true }
        switch g.op {
        case ">=": return v >= g.value
        case ">":  return v > g.value
        case "<=": return v <= g.value
        case "<":  return v < g.value
        case "==": return v == g.value
        default:   return true
        }
    }
}

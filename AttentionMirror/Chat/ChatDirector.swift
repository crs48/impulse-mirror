import Foundation
import SwiftData

/// A tappable suggested reply in the composer (the chat's "autocomplete").
struct ReplyChip: Identifiable, Hashable {
    let label: String
    let action: ChatAction
    var symbol: String? = nil
    var detail: String? = nil          // inline stat, e.g. "· 4 this wk" (0019)
    var prominent: Bool = false        // styled as the primary path (Continue)
    var id: String { "\(label)#\(action)" }
}

/// What a chip does. Reason chips carry their canonical key so the terminal
/// `Attempt` aggregates correctly in the mirror (0003).
enum ChatAction: Hashable {
    case reason(label: String, canonicalKey: String)
    case proceed       // Continue to <app>
    case pause         // Take a pause (SitWithFlow)
    case introspect    // Ask me something else (a bounded follow-up)
}

/// Today's reflection stats for one target — the same figures `ReflectionStatsView`
/// shows, reused for the chat's opening turn.
struct TodayStats {
    var count: Int
    var topReasonLabel: String?
}

/// The "assistant" — v1 is a deterministic, on-device, stats-grounded Director
/// (0018). It is honest about being scripted; a Foundation Models rung (iOS 26)
/// can replace the reply generators later without changing call sites. All copy is
/// non-judgmental and autonomy-supportive (0017) — it offers, never nags.
enum ChatDirector {

    // MARK: Today's stats (mirrors ReflectionStatsView.load, off the main actor)

    static func todayStats(targetId: UUID, container: ModelContainer) async -> TodayStats {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return await Task.detached(priority: .userInitiated) {
            let ctx = ModelContext(container)
            let today = (try? ctx.fetch(FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.target?.id == targetId && $0.startedAt >= startOfToday }))) ?? []
            let top = Dictionary(grouping: today, by: { $0.reasonLabel ?? "Not specified" })
                .map { ($0.key, $0.value.count) }
                .sorted { $0.1 > $1.1 }
                .first?.0
            return TodayStats(count: today.count, topReasonLabel: today.isEmpty ? nil : top)
        }.value
    }

    // MARK: Opening turn

    static func openingHeadline(target: Target, stats: TodayStats) -> String {
        switch stats.count {
        case 0:
            return "First time you've reached for \(target.displayName) today."
        case 1:
            return "You've reached for \(target.displayName) once already today."
        default:
            var line = "You've reached for \(target.displayName) \(stats.count) times today."
            if let top = stats.topReasonLabel, top != "Not specified" {
                // Scoped to "today" so it can't be read as the chip ordering, which
                // ranks over a longer window (0019 review).
                line += " Today, most often: \(top.lowercased())."
            }
            return line
        }
    }

    static func openingQuestion(target: Target) -> String {
        "What's pulling you toward \(target.displayName) right now?"
    }

    // MARK: Reflection reply (short, non-judgmental — 0017)

    static func reply(canonicalKey: String, target: Target) -> String {
        reflections[canonicalKey] ?? defaultReflection
    }

    private static let defaultReflection =
        "Thanks for naming it — noticing the why is the whole point. No judgment either way."

    private static let reflections: [String: String] = [
        "bored":        "Boredom is restless — it usually passes faster than it feels like it will.",
        "anxious":      "Reaching for a screen when anxious is really common. Naming it can take a little of its edge off.",
        "lonely":       "Wanting connection is human. Worth a beat to ask whether this app will actually give you that right now.",
        "avoidance":    "Sounds like there's something you're stepping away from. Okay to just notice that, without fixing it this second.",
        "habit":        "Autopilot is the strongest pull of all — and you just interrupted it, which is the hard part.",
        "tired":        "Winding down makes sense. A scroll can quietly wake the brain back up, though.",
        "seeking":      "Looking something specific up is a clear intention — easy to get pulled past it, so keep it in mind.",
        "connect":      "Reaching out to someone is a good reason. See if you can keep it to that.",
        "desire":       "Genuinely wanting it is a fine reason. Going in on purpose tends to feel better than on autopilot.",
        "notification": "A notification did its job and pulled you in. Does it still matter now that you're here?",
        "break":        "A real break can be restorative — the trick is choosing it rather than defaulting to it.",
        "checking":     "A quick check can be exactly that, or the start of a long scroll. Your call.",
    ]

    // MARK: Bounded introspection follow-ups (the "ask me something else" loop)

    /// One follow-up prompt for the given canonical reason and round (0-based).
    /// Returns nil once the small curated set is exhausted, so the loop never traps
    /// the user — Continue stays one tap away throughout (0017 autonomy).
    static func followUp(canonicalKey: String, round: Int) -> String? {
        let prompts = followUps[canonicalKey] ?? defaultFollowUps
        guard round >= 0, round < prompts.count else { return nil }
        return prompts[round]
    }

    private static let defaultFollowUps = [
        "If this feeling passed in a minute, would you still want to open it?",
        "What would feel good to do instead — even for 60 seconds?",
    ]

    private static let followUps: [String: [String]] = [
        "bored":     ["If the boredom lifted in 60 seconds, would you still open it?",
                      "What's one small thing nearby that might actually hold your attention?"],
        "anxious":   ["Where do you feel the anxiety in your body right now?",
                      "Will this app settle that feeling, or just pause it?"],
        "lonely":    ["Is there a specific person you're hoping to feel closer to?",
                      "Would messaging one real person beat scrolling right now?"],
        "avoidance": ["What's the thing you'd be stepping away from?",
                      "How would two minutes on that feel, compared to opening this?"],
        "habit":     ["Did anything actually prompt this, or was it pure reflex?",
                      "What were you doing in the ten seconds before you reached for it?"],
        "tired":     ["Is it rest you want, or just a screen?",
                      "Would your body rather wind down a different way?"],
    ]

    // MARK: Decision chips (after a reason is given)

    static func decisionChips(target: Target, canIntrospect: Bool) -> [ReplyChip] {
        var chips: [ReplyChip] = [
            ReplyChip(label: "Continue to \(target.displayName)", action: .proceed,
                      symbol: "arrow.right", prominent: true),
            ReplyChip(label: "Take a pause", action: .pause, symbol: "pause.circle"),
        ]
        if canIntrospect {
            chips.append(ReplyChip(label: "Ask me something else", action: .introspect,
                                   symbol: "questionmark.circle"))
        }
        return chips
    }
}

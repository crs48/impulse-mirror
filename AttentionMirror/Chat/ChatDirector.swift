import Foundation
import SwiftData

/// A tappable suggested reply in the composer (the chat's "autocomplete").
struct ReplyChip: Identifiable, Hashable {
    let label: String
    let action: ChatAction
    var symbol: String? = nil
    var detail: String? = nil          // inline stat, e.g. "· 4 this wk" (0019)
    var id: String { "\(label)#\(action)" }
}

/// What a chip does. Reason chips carry their canonical key so the terminal
/// `Attempt` aggregates correctly in the mirror (0003).
enum ChatAction: Hashable {
    case reason(label: String, canonicalKey: String)  // the first reason named
    case reply(String)                                // a conversational reply (0020)
    case proceed                                      // Open <app>
    case breather                                     // inline 60-second breather (0020)
    case introspect                                   // Go deeper
    case leave                                        // Put it down (0020)
    case dismiss                                      // just close (e.g. "I'll open it myself")
}

/// Today's reflection stats for one target — the same figures `ReflectionStatsView`
/// shows, reused for the chat's opening turn.
struct TodayStats {
    var count: Int
    var topReasonLabel: String?
}

/// The chat's front matter + **engine selector** (0018/0020). The opening stats turn
/// is deterministic; the back-and-forth that follows is delegated to a `ChatEngine`
/// — Apple Intelligence when available, the scripted floor otherwise.
enum ChatDirector {

    // MARK: Engine selection (the 0018 ladder, made real in 0020)

    /// Pick the introspection engine: on-device Apple Intelligence when it's
    /// available and enabled, else the always-on scripted floor. The demo and the
    /// "AI-guided reflection" opt-out both force scripted.
    @MainActor
    static func engine(isDemo: Bool) -> any ChatEngine {
        guard !isDemo, IntrospectionSettings.shared.aiGuided else { return ScriptedEngine() }
        if #available(iOS 26, *), FoundationModelEngine.isAvailable {
            return FoundationModelEngine()       // on-device Apple Intelligence (0020)
        }
        return ScriptedEngine()                  // the always-on floor
    }
    // FoundationModelEngine (the iOS-26 rung) is defined in FoundationModelEngine.swift;
    // it self-reports availability and falls back to ScriptedEngine when the model is
    // unavailable, so this selector stays simple.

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
}

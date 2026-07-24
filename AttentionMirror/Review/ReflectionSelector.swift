import Foundation

/// Which reflection sessions earn a transcript slot in the digest (0041):
/// substantive first, capped hard, sensitive never. Deterministic, so the
/// same week always renders the same document. Operates on plain values so
/// tests need no SwiftData.
enum ReflectionSelector {
    static let maxSessions = 8
    static let maxPerApp = 3
    static let maxTurns = 12
    /// Questions are app-authored and short; answers are the user's spoken
    /// words and can run to essays, which are exactly the material the model
    /// aggregates (the freeform pivot). A two minute ramble is ~1,800 chars;
    /// cap above it so real essays survive, and only true marathons trim.
    static let maxQuestionChars = 200
    static let maxAnswerChars = 2_000

    /// One session's raw material, already joined from ChatMessage rows.
    struct Thread {
        var appName: String
        var startedAt: Date
        var isCountedReach: Bool
        /// (isUser, text, isSensitive, isProbe) in chronological order.
        var turns: [(isUser: Bool, text: String, isSensitive: Bool, isProbe: Bool)]
    }

    /// A session is substantive when the user actually said something in
    /// their own words, not just tapped chips.
    static func isSubstantive(_ thread: Thread) -> Bool {
        thread.turns.contains { $0.isUser && !$0.isProbe && $0.text.count > 12 }
    }

    static func select(_ threads: [Thread]) -> [Thread] {
        var perApp: [String: Int] = [:]
        var kept: [Thread] = []
        let candidates = threads
            .filter(\.isCountedReach)
            .filter { !$0.turns.contains(where: \.isSensitive) }
            .filter(isSubstantive)
            .sorted { userTextLength($0) > userTextLength($1) }
        for thread in candidates {
            guard kept.count < maxSessions, perApp[thread.appName, default: 0] < maxPerApp
            else { continue }
            kept.append(truncated(thread))
            perApp[thread.appName, default: 0] += 1
        }
        // Chronological in the document, however they ranked.
        return kept.sorted { $0.startedAt < $1.startedAt }
    }

    /// Renders one selected thread as a transcript block: "###" header, then
    /// Q:/A: lines, probe answers as parenthetical asides.
    static func renderBlock(_ thread: Thread, calendar: Calendar = .current) -> String {
        let df = DateFormatter()
        df.calendar = calendar
        df.dateFormat = "EEE h:mma"
        var out = "### \(thread.appName), \(df.string(from: thread.startedAt).lowercased())\n"
        for turn in thread.turns.prefix(maxTurns) {
            let cap = turn.isUser ? maxAnswerChars : maxQuestionChars
            let text = String(turn.text.prefix(cap))
            if turn.isProbe { out += "(\(text))\n" }
            else { out += (turn.isUser ? "A: " : "Q: ") + text + "\n" }
        }
        return String(out.dropLast())
    }

    private static func userTextLength(_ thread: Thread) -> Int {
        thread.turns.filter { $0.isUser && !$0.isProbe }.map(\.text.count).reduce(0, +)
    }

    private static func truncated(_ thread: Thread) -> Thread {
        var t = thread
        t.turns = Array(t.turns.prefix(maxTurns))
        return t
    }
}

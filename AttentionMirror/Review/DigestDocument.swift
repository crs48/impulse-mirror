import Foundation

/// Renders the model-facing markdown document (0041). One place owns the
/// format so fixtures, the lab, and production requests can never drift:
/// a fenced JSON block for the numbers (the only quantitative source), a
/// complete reach-log table, and the selected reflection transcripts.
/// Markdown because it measures 30 to 40 percent fewer tokens than JSON for
/// the same content and models read tables and dialogue natively (0041).
enum DigestDocument {
    /// A 4,000-reach week would otherwise render a 40K-token log.
    static let maxLogRows = 250

    static func render(_ digest: WeeklyDigest) -> String {
        var doc = "# Week ending \(digest.weekEnding)\n\n"
        doc += "## Numbers (the only source for counts)\n```json\n"
        doc += (try? OpenRouterClient.digestEncoder.encode(digest.numbersOnly))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        doc += "\n```\n"

        // 0042/0046 — the history layer: context before detail, so it sits
        // between the Numbers block and the reach log.
        if let history = digest.history, !history.isEmpty {
            doc += "\n## History\n"
            doc += "| week of | reaches | opened | top app |\n|---|---|---|---|\n"
            doc += history.map { "| \($0) |" }.joined(separator: "\n") + "\n"
        }
        if let past = digest.pastReviews, !past.isEmpty {
            if digest.history?.isEmpty ?? true { doc += "\n## History\n" }
            doc += "\nWhat your past reviews said:\n"
            doc += past.map { "- \($0)" }.joined(separator: "\n") + "\n"
        }

        if let log = digest.reachLog, !log.isEmpty {
            doc += "\n## Reach log\n"
            doc += "| day | time | app | reason | outcome |\n|---|---|---|---|---|\n"
            doc += log.prefix(maxLogRows).map { "| \($0) |" }.joined(separator: "\n")
            if log.count > maxLogRows {
                doc += "\n\n...and \(log.count - maxLogRows) more reaches not shown."
            }
            doc += "\n"
        }

        if let reflections = digest.reflections, !reflections.isEmpty {
            doc += "\n## Reflections\n\n"
            doc += reflections.joined(separator: "\n\n") + "\n"
        }
        return doc
    }
}

import Foundation

/// The study report's voice lint (0078, mechanical half) — runs over a
/// RENDERED `StudyReport`, the artifact the goldens pin. Deterministic and
/// cheap, like `ReviewLint` (0040), whose vocabulary it reuses so the two
/// spines cannot drift apart on what a banned word is.
///
/// Rules (0083 WP3):
///  - Banned tokens: `ReviewLint.bannedPhrases` ∪ `ReviewLint.shameVocabulary`
///    plus "toxic" and standalone " should " (space-padded, so "shoulder"
///    survives; "you should" was already banned). Applies to every block
///    text, chip text, chip caption, and the meta hidden note.
///  - No em dash, no "{", anywhere in that same text set. A "{" is a slot
///    leak (the 0071 object-replacement lesson, data-file edition).
///  - No " | " separator and no newline in BLOCK text (the templates file's
///    own rules; chips are user words and may wrap however the user wrote
///    them).
///  - Number-or-quote: every `stat` block's text carries a numeral or a
///    verbatim quote (a quoted span). `chrome` blocks are exempt from this
///    rule ONLY — banned tokens still apply. Chips are quotes by
///    construction and satisfy the rule inherently.
enum StudyLint {
    struct Violation: Equatable, CustomStringConvertible {
        var location: String   // "reasons/reasons.skips", "quotes/chip[0]", …
        var rule: String
        var detail: String
        var description: String { "\(location): \(rule) (\(detail))" }
    }

    /// The full banned list. ReviewLint's two lists are the base; "addicted"
    /// is covered by "addict" substring matching.
    static let bannedTokens: [String] =
        ReviewLint.bannedPhrases + ReviewLint.shameVocabulary + ["toxic", " should "]

    static func check(_ report: StudyReport) -> [Violation] {
        var violations: [Violation] = []

        func scanCommon(_ text: String, at location: String) {
            let padded = " \(text.lowercased()) "
            for token in bannedTokens where padded.contains(token) {
                violations.append(Violation(
                    location: location, rule: "banned token",
                    detail: token.trimmingCharacters(in: .whitespaces)))
            }
            if text.contains(ReviewLint.emDash) {
                violations.append(Violation(location: location, rule: "em dash", detail: text))
            }
            if text.contains("{") {
                violations.append(Violation(location: location, rule: "slot leak", detail: text))
            }
        }

        for section in report.sections {
            for block in section.blocks ?? [] {
                let location = "\(section.key.rawValue)/\(block.templateID)"
                scanCommon(block.text, at: location)
                if block.text.contains(" | ") {
                    violations.append(Violation(location: location,
                                                rule: "' | ' separator", detail: block.text))
                }
                if block.text.contains("\n") {
                    violations.append(Violation(location: location,
                                                rule: "newline", detail: block.text))
                }
                if block.kind == .stat, !containsNumberOrQuote(block.text) {
                    violations.append(Violation(location: location,
                                                rule: "stat without number or quote",
                                                detail: block.text))
                }
            }
            for (index, chip) in (section.chips ?? []).enumerated() {
                let location = "\(section.key.rawValue)/chip[\(index)]"
                scanCommon(chip.text, at: location)
                if let caption = chip.caption { scanCommon(caption, at: location + "/caption") }
            }
        }
        if let note = report.meta.hiddenNote {
            scanCommon(note, at: "meta/hidden_note")
        }
        return violations
    }

    /// A numeral anywhere, or a non-empty double-quoted span (the verbatim
    /// quote form every quoting template uses).
    static func containsNumberOrQuote(_ text: String) -> Bool {
        if text.contains(where: \.isNumber) { return true }
        guard let first = text.firstIndex(of: "\"") else { return false }
        guard let second = text[text.index(after: first)...].firstIndex(of: "\"") else { return false }
        return text.distance(from: first, to: second) > 1
    }
}

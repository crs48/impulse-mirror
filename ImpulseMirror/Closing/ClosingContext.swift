import Foundation

/// One anomaly question card (0081 board 1b): the detector's observation
/// line and its question line, both rendered through the frozen templates
/// (`StudyTemplates.fill`, slot-or-die) from the fills the finding carries —
/// the closing UI composes no words of its own.
struct ClosingQuestion: Equatable, Identifiable {
    var id: WeekInstance.DetectorID
    var observation: String
    var question: String

    /// Gate D2 as answered for WP6: the closing may surface up to THREE
    /// questions (WP3's `closingQuestions` cap of two is that package's
    /// output contract, not this one's — findings carry both fills).
    static let cap = 3

    /// Curiosity order is the findings' own (strongest first). A finding
    /// whose observation or question fails to fill is dropped, never padded.
    static func build(from findings: [DetectorFinding],
                      templates: StudyTemplates) -> [ClosingQuestion] {
        findings.compactMap { finding -> ClosingQuestion? in
            guard let observation = templates.fill(finding.observation.templateID,
                                                   finding.observation.slots),
                  let question = templates.fill(finding.question.templateID,
                                                finding.question.slots)
            else { return nil }
            return ClosingQuestion(id: finding.id,
                                   observation: observation.text,
                                   question: question.text)
        }
        .prefix(cap)
        .map { $0 }
    }
}

/// A top-quote option for the share-card title pick (gate D3: the title is
/// the USER'S pick from `quotes.top` — never generated, never curated).
struct QuoteOption: Equatable, Identifiable {
    var id: UUID
    /// Verbatim.
    var text: String
    /// "Fri 10:42 PM · Feeling alone" — timestamp plus cluster label, the
    /// report chips' caption form. Label omitted for unclassified.
    var caption: String
}

/// A door-seeded intention suggestion (0081 board 3a's Week-2 chips). Passed
/// IN as data: doors are the renderer's to compute, so WP5/WP8 hand the
/// labels over and WP6 only records the pick.
struct IntentionOption: Equatable, Identifiable {
    var doorID: WeekInstance.DoorID?
    var label: String

    var id: String { doorID?.rawValue ?? "freeform-\(label)" }
}

/// Everything the closing flow needs, computed once from data — no store, no
/// pack files — which is what keeps every closing screen previewable from
/// the dense fixture alone (0083 WP6 DoD).
struct ClosingContext {
    var appName: String
    var weekIndex: Int
    /// Logged reasons — the intro's headline number.
    var reasonsCount: Int
    var units: [SortUnit]
    var questions: [ClosingQuestion]
    var quoteOptions: [QuoteOption]
    var intentionOptions: [IntentionOption]

    static func build(week: WeekInstance,
                      templates: StudyTemplates,
                      intentionOptions: [IntentionOption] = []) -> ClosingContext {
        let metrics = StudyMetrics(week: week)
        let findings = StudyDetectors.findings(from: metrics)
        let quoteOptions: [QuoteOption] = (week.quotes?.top ?? []).compactMap { id in
            guard let reach = metrics.reach(id: id), let text = reach.reflection
            else { return nil }
            let stamp = StudyFormat.timeCaption(reach.at)
            let label = metrics.cluster(of: id)?.label
            return QuoteOption(id: id, text: text,
                               caption: label.map { "\(stamp) · \($0)" } ?? stamp)
        }
        return ClosingContext(appName: week.study.appName,
                              weekIndex: week.study.weekIndex,
                              reasonsCount: week.loggedReaches.count,
                              units: SortEngine.units(from: week),
                              questions: ClosingQuestion.build(from: findings,
                                                               templates: templates),
                              quoteOptions: quoteOptions,
                              intentionOptions: intentionOptions)
    }
}

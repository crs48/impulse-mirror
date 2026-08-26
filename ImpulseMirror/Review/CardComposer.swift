import Foundation

/// Deterministic card selection (0045) — document-side only since the 0080
/// swap. No deck is built from this manifest any more; it survives because
/// the model-facing document renders a Cards block from it and the
/// `DocumentGoldenTests` ↔ `lab/tools/conformance.ts` ratchet pins that
/// document byte for byte (see `CardWireTypes.swift` for the whole story).
/// `dominantHour` is also live in its own right: `WeeklyDigest.allNumerals`
/// and `TemplateWriter`'s noticing line both read it.
enum CardComposer {
    /// The hero needs a real subject, not a two-reach cameo.
    static let topAppFloor = 5
    /// A clock card needs an actual peak: the busiest hour must carry at
    /// least this many reaches and stand clear of the week's typical hour.
    static let clockPeakFloor = 3

    /// Hero first, closer last, stat cards between — five kinds maximum, and a
    /// thin week deals fewer.
    static func manifest(for digest: WeeklyDigest) -> [CardManifestEntry] {
        var entries: [CardManifestEntry] = [.init(kind: .essay, numbers: [])]

        if let top = digest.apps.first, top.reaches >= topAppFloor {
            var numbers = [top.reaches]
            numbers += (top.comparison ?? "").numerals.compactMap(Int.init)
            entries.append(.init(kind: .topApp, app: top.app,
                                 peakHour: top.peakHour, numbers: numbers))
        }

        if let peak = dominantHour(digest.hourHistogram) {
            entries.append(.init(kind: .clock, peakHour: peak,
                                 numbers: [digest.hourHistogram[peak]]))
        }

        // `quotable`, not `loggedAnswers` (0071): a week whose only
        // reflections came from the guided drawer has plenty in its reach log
        // and nothing the card can honestly put in quotation marks, so it
        // earns no ownWords card at all.
        if !digest.quotable.isEmpty {
            entries.append(.init(kind: .ownWords, numbers: []))
        }

        entries.append(.init(kind: .archetype, numbers: []))
        return entries
    }

    /// The busiest hour, if it clearly dominates: at least `clockPeakFloor`
    /// reaches and at least twice the median bucket. A flat histogram has no
    /// witching hour, and the card gate says so.
    static func dominantHour(_ histogram: [Int]) -> Int? {
        guard histogram.count == 24,
              let peak = histogram.max(), peak >= clockPeakFloor else { return nil }
        let sorted = histogram.sorted()
        let median = sorted[histogram.count / 2]
        guard peak >= 2 * max(1, median) else { return nil }
        return histogram.firstIndex(of: peak)
    }
}

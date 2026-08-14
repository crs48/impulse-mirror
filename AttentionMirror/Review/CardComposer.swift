import Foundation

/// Deterministic card selection (0045). A card is a claim, and claims need
/// evidence floors (0037): every gate below is computed in Swift from the
/// digest, so the same week always deals the same deck and the model never
/// decides what the week was about — only how to say it.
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

    /// The deterministic archetype (0045): the template's pick, and the
    /// stand-in when a model's choice falls outside the closed list. Rules
    /// run in order; the first that fits names the week.
    static func archetype(for digest: WeeklyDigest) -> Archetype {
        let total = digest.totalReaches
        let peak = dominantHour(digest.hourHistogram)

        if total < 15 { return .theGhost }
        if digest.apps.count == 1 { return .oneAppWonder }
        if let top = digest.apps.first, top.reaches * 2 >= total { return .oneAppWonder }
        if let peak, peak >= 22 || peak <= 2 { return .midnightScroller }
        if let peak, (5...9).contains(peak) { return .morningChecker }
        if digest.apps.count >= 5 { return .channelSurfer }
        if peak != nil { return .creatureOfHabit }
        return .theRegular
    }
}

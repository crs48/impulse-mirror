import Foundation

/// One thing the user judges in the pile sort (0081 boards 2b/2c): either a
/// named pile (its name a verbatim fragment — validated upstream by
/// `StudyMetrics`) or a bare parent cluster carrying the pre-grouped tail.
struct SortUnit: Equatable, Identifiable {
    enum Kind: Equatable {
        /// A validated pile inside the top-10 cap. The outcome key is the
        /// pile id.
        case pile(parent: ClusterID)
        /// A cluster's remainder: unpiled reflections plus the members of any
        /// piles the cap squeezed out. The outcome writes the bare cluster id
        /// AND every squeezed-out pile id (same verdict), so
        /// `StudyMetrics.SortResolution`'s coverage arithmetic — pile keys
        /// cover pile members, bare keys cover the unpiled remainder — counts
        /// every reflection exactly once.
        case clusterTail(ClusterID, tailPileIDs: [String])
    }

    /// The outcome key: pile id, or bare cluster raw value.
    var id: String
    var kind: Kind
    /// Pile name (verbatim fragment) or the cluster's frozen label.
    var name: String
    /// Every reflection in the unit, oldest first — the 2b rule: all of it
    /// readable before judging.
    var entries: [SortEntry]

    var count: Int { entries.count }
}

struct SortEntry: Equatable, Identifiable {
    var id: UUID
    var at: Date
    /// Verbatim, always.
    var text: String
}

/// One applied verdict, in order — the undo stack IS this array, and the
/// draft persists it as-is.
struct SortStep: Equatable, Codable {
    var unitID: String
    var verdict: WeekInstance.SortVerdict
}

/// The pure sort logic (0083 WP6: factored out of the view): builds the
/// units from a week, caps piles at ten with the tail pre-grouped under
/// parent clusters (0081's amendment), applies and undoes verdicts, and
/// accumulates the outcome dictionary in the frozen
/// `WeekInstance.Sort.outcomes` shape.
enum SortEngine {
    /// 0081: sorting 23 piles is minutes of work; the top ~10 by count sort
    /// individually and the rest ride their parent clusters.
    static let pileCap = 10

    /// Units in presentation order: descending by member count, ties broken
    /// piles-before-tails, then canonical cluster order, then id — fully
    /// deterministic, so a paused sort resumes into the same sequence.
    static func units(from week: WeekInstance) -> [SortUnit] {
        let metrics = StudyMetrics(week: week)
        let assignments = week.clusters?.assignments ?? [:]
        guard !assignments.isEmpty else { return [] }

        var reachesByID: [String: WeekInstance.Reach] = [:]
        for reach in week.reaches {
            reachesByID[reach.id.uuidString.lowercased()] = reach
        }

        func members(of pile: WeekInstance.Pile) -> [WeekInstance.Reach] {
            pile.reflectionIds.compactMap { id -> WeekInstance.Reach? in
                let key = id.uuidString.lowercased()
                guard let reach = reachesByID[key], reach.reflection != nil,
                      assignments[key] == pile.parentClusterId else { return nil }
                return reach
            }
        }

        func entries(_ reaches: [WeekInstance.Reach]) -> [SortEntry] {
            reaches
                .compactMap { reach -> SortEntry? in
                    guard let text = reach.reflection else { return nil }
                    return SortEntry(id: reach.id, at: reach.at, text: text)
                }
                .sorted { a, b in a.at != b.at ? a.at < b.at : a.id.uuidString < b.id.uuidString }
        }

        let canonicalIndex = { (id: ClusterID) in ClusterID.allCases.firstIndex(of: id)! }

        // Valid piles (verbatim-checked by StudyMetrics), largest first.
        let rankedPiles = metrics.validPiles.sorted { a, b in
            let ac = members(of: a).count, bc = members(of: b).count
            if ac != bc { return ac > bc }
            if a.parentClusterId != b.parentClusterId {
                return canonicalIndex(a.parentClusterId) < canonicalIndex(b.parentClusterId)
            }
            return a.id < b.id
        }
        let kept = Array(rankedPiles.prefix(pileCap))
        let squeezed = Array(rankedPiles.dropFirst(pileCap))

        var pileUnits: [SortUnit] = kept.map { pile in
            SortUnit(id: pile.id, kind: .pile(parent: pile.parentClusterId),
                     name: pile.name, entries: entries(members(of: pile)))
        }
        pileUnits.removeAll { $0.entries.isEmpty }

        // The tail: every classified reflection not inside a kept pile,
        // grouped under its bare cluster. Dissolved piles land here too —
        // their outcome keys are ignored by the aggregation, so the bare key
        // is the one that must carry their members.
        var keptMemberIDs = Set<String>()
        for pile in kept {
            for reach in members(of: pile) {
                keptMemberIDs.insert(reach.id.uuidString.lowercased())
            }
        }
        var tailByCluster: [ClusterID: [WeekInstance.Reach]] = [:]
        for (key, cluster) in assignments where cluster != .unclassified {
            guard !keptMemberIDs.contains(key),
                  let reach = reachesByID[key], reach.reflection != nil else { continue }
            tailByCluster[cluster, default: []].append(reach)
        }
        var squeezedByCluster: [ClusterID: [String]] = [:]
        for pile in squeezed {
            squeezedByCluster[pile.parentClusterId, default: []].append(pile.id)
        }

        let tailUnits: [SortUnit] = tailByCluster.compactMap { cluster, reaches in
            guard let label = cluster.label else { return nil }
            return SortUnit(id: cluster.rawValue,
                            kind: .clusterTail(cluster,
                                               tailPileIDs: (squeezedByCluster[cluster] ?? []).sorted()),
                            name: label,
                            entries: entries(reaches))
        }

        func rank(_ a: SortUnit, _ b: SortUnit) -> Bool {
            if a.count != b.count { return a.count > b.count }
            switch (a.kind, b.kind) {
            case (.pile, .clusterTail): return true
            case (.clusterTail, .pile): return false
            case let (.pile(pa), .pile(pb)) where pa != pb:
                return canonicalIndex(pa) < canonicalIndex(pb)
            case let (.clusterTail(ca, _), .clusterTail(cb, _)) where ca != cb:
                return canonicalIndex(ca) < canonicalIndex(cb)
            default:
                return a.id < b.id
            }
        }
        return (pileUnits + tailUnits).sorted(by: rank)
    }

    /// The frozen outcome dictionary for a finished (or paused) sort: pile
    /// units write their pile id; tail units write the bare cluster id plus
    /// every squeezed-out pile id under the same verdict (see
    /// `Kind.clusterTail`). Later steps for the same unit win, though the
    /// flow never produces one.
    static func outcomes(units: [SortUnit], steps: [SortStep]) -> [String: WeekInstance.SortVerdict] {
        let unitsByID = Dictionary(uniqueKeysWithValues: units.map { ($0.id, $0) })
        var out: [String: WeekInstance.SortVerdict] = [:]
        for step in steps {
            guard let unit = unitsByID[step.unitID] else { continue }
            out[unit.id] = step.verdict
            if case .clusterTail(_, let tailPileIDs) = unit.kind {
                for pileID in tailPileIDs { out[pileID] = step.verdict }
            }
        }
        return out
    }
}

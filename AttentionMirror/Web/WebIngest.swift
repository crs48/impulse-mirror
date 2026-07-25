import Foundation
import SwiftData

/// Folds the extensions' App Group droppings into SwiftData on app foreground
/// (0033): pending captures → `WebTarget` rows, visit slices → stitched
/// `WebVisit` rows. The app is the only writer to the database; extensions
/// only ever touch the suite/container.
@MainActor
enum WebIngest {

    /// Both halves + a fresh rules publish (captures change the tracked set).
    static func run(context: ModelContext? = nil,
                    suite: UserDefaults = AppGroup.defaults) {
        let ctx = context ?? AppDatabase.shared.context
        ingestCaptures(context: ctx, suite: suite)
        ingestVisits(context: ctx)
        WebRulesPublisher.publish(suite: suite)
    }

    // MARK: Captures → WebTarget

    /// Dedupe by (host, path, scope): re-sharing an already-tracked site
    /// re-tracks it (soft-untrack undo) instead of duplicating the rule.
    static func ingestCaptures(context: ModelContext,
                               suite: UserDefaults = AppGroup.defaults) {
        let captures = WebCaptureInbox.drain(suite: suite)
        guard !captures.isEmpty else { return }
        var count = existingCount(context)
        for c in captures {
            let host = WebTarget.normalizeHost(c.host)
            guard !host.isEmpty else { continue }
            let path = c.scope == WebMatchScope.page ? c.path : ""
            if let existing = find(host: host, path: path, scope: c.scope, in: context) {
                existing.isTracked = true
                continue
            }
            context.insert(WebTarget(host: host,
                                     displayName: host,
                                     matchScope: c.scope,
                                     path: path,
                                     sortOrder: count))
            count += 1
        }
        context.saveRecordingFailure()
    }

    // MARK: Slices → WebVisit

    /// Gap between slices (of the same rule) below which they belong to one
    /// visit — matches the bounce window, so "left and came right back" reads
    /// as one stay in the mirror too.
    static let stitchGap: TimeInterval = 60

    static func ingestVisits(context: ModelContext,
                             slices: [WebVisitOutbox.Slice]? = nil) {
        let drained = slices ?? WebVisitOutbox.drain()
        guard !drained.isEmpty else { return }
        for (ruleId, visits) in stitch(drained) {
            // Sensitive rules never log durations (0002); the content script and
            // handler both skip them, this guard is defense in depth.
            guard let target = target(id: ruleId, in: context), !target.isSensitive
            else { continue }
            for v in visits {
                context.insert(WebVisit(webTarget: target,
                                        startedAt: v.startedAt,
                                        seconds: v.seconds,
                                        sliceCount: v.sliceCount,
                                        endedReason: v.endedReason))
            }
        }
        context.saveRecordingFailure()
    }

    /// Pure stitching, separated for tests. Slices carry their flush time (end)
    /// and length; per rule we sort by start and union the intervals: a gap
    /// > `stitchGap` closes the visit, overlap (two tabs on one domain) counts
    /// once instead of double.
    struct StitchedVisit: Equatable {
        let startedAt: Date
        let seconds: Double
        let sliceCount: Int
        let endedReason: String
    }

    static func stitch(_ slices: [WebVisitOutbox.Slice]) -> [UUID: [StitchedVisit]] {
        var result: [UUID: [StitchedVisit]] = [:]
        let byRule = Dictionary(grouping: slices, by: \.ruleId)
        for (ruleId, group) in byRule {
            let sorted = group.sorted {
                ($0.at.timeIntervalSince1970 - $0.secs) < ($1.at.timeIntervalSince1970 - $1.secs)
            }
            var visits: [StitchedVisit] = []
            var start: Double = 0, covered: Double = 0, union: Double = 0
            var count = 0, lastKind = ""

            func close() {
                guard count > 0 else { return }
                visits.append(StitchedVisit(startedAt: Date(timeIntervalSince1970: start),
                                            seconds: union, sliceCount: count, endedReason: lastKind))
                count = 0; union = 0
            }

            for s in sorted {
                let end = s.at.timeIntervalSince1970
                let begin = end - s.secs
                if count == 0 {
                    start = begin; covered = begin
                } else if begin - covered > stitchGap {
                    close()
                    start = begin; covered = begin
                }
                union += max(0, end - max(begin, covered))   // overlap counted once
                covered = max(covered, end)
                count += 1
                lastKind = s.kind
            }
            close()
            result[ruleId] = visits
        }
        return result
    }

    private static func existingCount(_ context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<WebTarget>())) ?? 0
    }

    // Context-scoped lookups (not `WebTargetStore.shared`) so tests can run
    // against throwaway in-memory containers.
    private static func find(host: String, path: String, scope: String,
                             in context: ModelContext) -> WebTarget? {
        var d = FetchDescriptor<WebTarget>(
            predicate: #Predicate { $0.host == host && $0.path == path && $0.matchScope == scope }
        )
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    private static func target(id: UUID, in context: ModelContext) -> WebTarget? {
        var d = FetchDescriptor<WebTarget>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }
}

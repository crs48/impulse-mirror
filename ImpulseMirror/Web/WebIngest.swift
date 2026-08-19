import Foundation
import SwiftData

/// Folds the extensions' App Group droppings into SwiftData on app foreground
/// (0033, slimmed 0054): pending captures → `WebTarget` rows. The app is the
/// only writer to the database; extensions only ever touch the suite.
@MainActor
enum WebIngest {

    /// Captures + a fresh rules publish (captures change the tracked set).
    static func run(context: ModelContext? = nil,
                    suite: UserDefaults = AppGroup.defaults) {
        let ctx = context ?? AppDatabase.shared.context
        ingestCaptures(context: ctx, suite: suite)
        WebRulesPublisher.publish(suite: suite)
        // 0054 — time-on-site is gone; purge the slices file a pre-0054
        // extension left in the App Group container (the one piece of dead
        // data the migration cannot reach).
        if let legacy = AppGroup.containerURL?.appendingPathComponent("web-visits.jsonl") {
            try? FileManager.default.removeItem(at: legacy)
        }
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

}

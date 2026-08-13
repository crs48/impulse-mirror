import Foundation
import SwiftData

/// Creating a Mirror for a catalog app — the one place it happens (0072).
///
/// Extracted from `TrackedAppsView.open` when onboarding gained its own picker
/// screen. Two screens creating targets meant two emitters of
/// `firstTargetAdded`, and this app has already been through that: the deleted
/// 0011 onboarding sent it alongside the catalog, which is how one of them
/// silently stops firing and the funnel quietly halves.
///
/// The event's rules live here with it: read *before* the insert, sent only
/// once the save has succeeded — a conversion we report but did not persist is
/// worse than one we miss — and carrying no app name, per `AnalyticsEvent`.
@MainActor
enum MirrorCreation {

    /// Track `entry`, creating its `Target` if this is the first time, and
    /// return it. Re-tracking an app the user previously untracked reuses the
    /// existing row: untracking is soft (0016), so its history and — more
    /// importantly — its UUID survive, and Shortcuts automations pin that UUID
    /// forever (0065).
    @discardableResult
    static func track(_ entry: SchemeRegistry.Entry, in ctx: ModelContext) -> Target {
        let scheme = SchemeRegistry.normalize(entry.scheme)
        let existing = allTargets(in: ctx)
        let isFirst = existing.isEmpty

        let target: Target
        if let found = existing.first(where: { $0.urlScheme == scheme }) {
            if !found.isTracked { found.isTracked = true }
            target = found
        } else {
            target = Target(displayName: entry.name, urlScheme: scheme,
                            sfSymbol: entry.symbol, sortOrder: existing.count)
            ctx.insert(target)
        }
        ctx.saveRecordingFailure()
        if isFirst { UsageAnalytics.shared.send(.firstTargetAdded) }
        return target
    }

    private static func allTargets(in ctx: ModelContext) -> [Target] {
        (try? ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
    }
}

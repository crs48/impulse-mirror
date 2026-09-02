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
/// The event's rules live here with it: "is this the first?" is read *before*
/// the insert, the send comes after the save rather than before it, and it
/// carries no app name, per `AnalyticsEvent`.
///
/// Note what "after the save" does and does not buy. `saveRecordingFailure`
/// logs a failure and returns, so a save that threw still reports the
/// conversion — the ordering keeps the event from racing the write, not from
/// outliving it. Making it strictly conditional would mean a save that reports
/// its own outcome, which is a change to `FailureLog`'s contract and not one
/// to make for an analytics count; the failure it would catch is already
/// recorded as `dataSaveThrew` next to it.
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
        let formers = entry.formerSchemes.map(SchemeRegistry.normalize)
        let existing = allTargets(in: ctx)
        let isFirst = existing.isEmpty

        let target: Target
        if let found = existing.first(where: { $0.urlScheme == scheme }) {
            if !found.isTracked { found.isTracked = true }
            target = found
        } else if let rekeyed = existing.first(where: { formers.contains($0.urlScheme) }) {
            // The app changed address (0088: Apple News died as `applenews://`
            // and returned as a universal link). Adopt the user's existing row
            // — their history and, above all, their UUID (0065: Shortcuts pins
            // it forever) — and heal its address forward: the old one is on
            // `formerSchemes` precisely because it no longer opens anything.
            // Matching by former address, never by name: a pre-0059 custom app
            // may share a catalog name, but an address the catalog itself once
            // shipped identifies the same app (see `retrack` below).
            rekeyed.urlScheme = scheme
            if !rekeyed.isTracked { rekeyed.isTracked = true }
            target = rekeyed
        } else {
            target = Target(displayName: entry.name, urlScheme: scheme,
                            sfSymbol: entry.symbol, sortOrder: existing.count)
            ctx.insert(target)
        }
        // 0077 — an observation window opens wherever tracking turns on. Both
        // branches, because a re-tracked app starts a NEW window: the gap since
        // its last one is the fact worth keeping. Idempotent, so an app that is
        // somehow already open does not stack a second.
        target.beginObserving(in: ctx)
        ctx.saveRecordingFailure()
        if isFirst { UsageAnalytics.shared.send(.firstTargetAdded) }
        return target
    }

    /// Re-track a `Target` that already exists, whatever created it.
    ///
    /// Separate from `track` because a row the user can already see must be
    /// matched by **identity**, not by looking its name up in the catalog. A
    /// pre-0059 custom app may share a display name with a catalog one while
    /// having a different scheme, and `track` dedupes by scheme — so routing
    /// that row through it inserted a second Target beside the user's own and
    /// left theirs untracked.
    ///
    /// Sends no event: this is not a first Mirror by definition, since the
    /// store already held this row.
    static func retrack(_ target: Target, in ctx: ModelContext) {
        // 0088 — the heal for a rekeyed app lives HERE, because this is the
        // tap path such a row actually takes: the catalog list claims it via
        // `formerSchemes`, so `row.target` is non-nil and `track` never runs.
        // Keyed by former address, never by name (see the doc above).
        let healed = SchemeRegistry.liveAddress(for: target.urlScheme)
        if healed != target.urlScheme { target.urlScheme = healed }
        if !target.isTracked { target.isTracked = true }
        // 0077 — see `track`. A re-tracked app opens a fresh window rather than
        // extending its last one, so the removal gap survives in the record.
        target.beginObserving(in: ctx)
        ctx.saveRecordingFailure()
    }

    private static func allTargets(in ctx: ModelContext) -> [Target] {
        (try? ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
    }
}

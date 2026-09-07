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
    /// `style` (0090) is chosen on the picker step before this runs, and is
    /// applied on re-tracking too: the user has just answered the question for
    /// this mirror, and a revived row that kept a year-old style would ignore
    /// them.
    ///
    /// **Optional, like `retrack`'s** (review, 2026-09-07): nil means "the
    /// caller has no opinion", and a caller with no opinion must not overwrite
    /// one the user already has. Defaulted to `.default` instead, this branch
    /// silently reset a Silent mirror to Standard for anyone who called
    /// `track` without the argument.
    @discardableResult
    static func track(_ entry: SchemeRegistry.Entry,
                      style: MirrorStyle? = nil,
                      in ctx: ModelContext) -> Target {
        let scheme = SchemeRegistry.normalize(entry.scheme)
        let existing = allTargets(in: ctx)
        let isFirst = existing.isEmpty

        let target: Target
        if let found = existing.first(where: { $0.urlScheme == scheme }) {
            if !found.isTracked { found.isTracked = true }
            if let style, found.mirrorStyle != style { found.mirrorStyle = style }
            target = found
        } else {
            target = Target(displayName: entry.name, urlScheme: scheme,
                            sfSymbol: entry.symbol, sortOrder: existing.count,
                            style: style ?? .default)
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
    static func retrack(_ target: Target, style: MirrorStyle? = nil, in ctx: ModelContext) {
        if !target.isTracked { target.isTracked = true }
        // Nil means "keep whatever it was" — re-tracking from the catalog
        // does not ask the style question, so it must not answer it either.
        if let style, target.mirrorStyle != style { target.mirrorStyle = style }
        // 0077 — see `track`. A re-tracked app opens a fresh window rather than
        // extending its last one, so the removal gap survives in the record.
        target.beginObserving(in: ctx)
        ctx.saveRecordingFailure()
    }

    private static func allTargets(in ctx: ModelContext) -> [Target] {
        (try? ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
    }
}

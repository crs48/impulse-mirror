import Foundation
import SwiftData

/// What the Overview reads from the store (0094), all of it by hand.
///
/// Never `@Query`: the home keeps a live one on `Target` and a mirror keeps one
/// on `Reach`, the Overview is pushed over both, and two observers on one model
/// across a push hang the app (0037; `MirrorStylesView` has the proof).
@MainActor
struct OverviewApps {
    /// Every app with something to show: the tracked ones in the home's order,
    /// then the removed ones that still have reaches. Removing a mirror keeps
    /// its history (0016), and this is where that history can be read.
    private(set) var all: [Target] = []
    /// What the page calls each of them.
    private(set) var names: [UUID: String] = [:]
    /// Is there a reach to ask an AI about? In the whole log, not among the apps
    /// or the dates on screen. A reflection somebody started is not one, and the
    /// drawer would have nothing to hand over.
    private(set) var hasReaches = false
    private var firstReach: [UUID: Date] = [:]

    init() {}

    init(in ctx: ModelContext) {
        let targets = (try? ctx.fetch(
            FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        for target in targets {
            let id = target.id
            var first = FetchDescriptor<Reach>(predicate: #Predicate { $0.target?.id == id },
                                               sortBy: [SortDescriptor(\.at)])
            first.fetchLimit = 1
            firstReach[id] = (try? ctx.fetch(first))?.first?.at
        }
        all = targets.filter(\.isTracked)
            + targets.filter { !$0.isTracked && firstReach[$0.id] != nil }
        names = OverviewPage.names(of: all)

        let aside = Array(MirrorStats.uncounted)
        var any = FetchDescriptor<Reach>(predicate: #Predicate { !aside.contains($0.surface) })
        any.fetchLimit = 1
        hasReaches = (try? ctx.fetch(any))?.isEmpty == false
    }

    /// The chip for all of them. A mirror the person named themself may be a book,
    /// and then "apps" is the wrong word.
    var allTitle: String { all.contains(where: \.isCustom) ? "All mirrors" : "All apps" }

    /// The first thing on record for the chosen apps: a reach, or a watched day.
    func earliest(_ filter: OverviewFilter) -> Date? {
        filter.scope(of: all)
            .flatMap { [firstReach[$0.id], $0.firstObserved] }
            .compactMap { $0 }
            .min()
    }

    /// One page, from the rows inside the dates it needs, an app at a time.
    ///
    /// One fetch for all of them took a tenth longer, because every row then has
    /// to be asked whose it is, and it read the apps that were not chosen as well.
    /// A web reach has no app, so it is never read: this page speaks about your
    /// apps, as the home does.
    func page(_ place: OverviewPlace, in ctx: ModelContext, now: Date = .now,
              calendar: Calendar = .current) -> OverviewPage {
        let period = place.period(now: now, earliest: earliest(place.filter), calendar: calendar)
        let span = OverviewPage.span(of: period, apps: all, filter: place.filter, now: now)
        let (start, end) = (span.start, span.end)
        let reaches = place.filter.scope(of: all).reduce(into: [UUID: [Reach]]()) { rows, app in
            let id = app.id
            rows[id] = try? ctx.fetch(FetchDescriptor<Reach>(predicate: #Predicate {
                $0.target?.id == id && $0.at >= start && $0.at < end
            }))
        }
        return OverviewPage(period: period, apps: all, filter: place.filter, reaches: reaches, now: now)
    }
}

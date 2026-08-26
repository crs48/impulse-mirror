import Foundation
import XCTest
@testable import ImpulseMirror

/// Shared plumbing for the WP3 study tests: repo-relative loading of the
/// frozen fixtures/templates (the `StudyContractsTests` `#filePath` pattern —
/// no test-resource plumbing, identical on the dev Mac, the self-hosted
/// runner, and a cold checkout), plus terse builders for synthetic weeks.
enum StudyTestData {
    static func repoURL(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)       // ImpulseMirrorTests/StudyTestSupport.swift
            .deletingLastPathComponent()       // ImpulseMirrorTests/
            .deletingLastPathComponent()       // repo root
            .appendingPathComponent(path)
    }

    static func week(_ fixture: String) throws -> WeekInstance {
        let data = try Data(contentsOf: repoURL("Packs/Fixtures/\(fixture)"))
        return try WeekInstance.decoder().decode(WeekInstance.self, from: data)
    }

    static func templates() throws -> StudyTemplates {
        try StudyTemplates(data: Data(contentsOf: repoURL("Packs/Templates/templates.json")))
    }

    // MARK: - Synthetic weeks (Mon 2026-08-17 … Sun 2026-08-23, wall-clock UTC)

    static func uuid(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8B00-%012d", n))!
    }

    static func study(family: StudyFamily = .socialFeed,
                      appName: String = "Instagram",
                      weekIndex: Int = 1) -> WeekInstance.Study {
        WeekInstance.Study(appId: appName.lowercased(), appName: appName,
                           packId: appName.lowercased(), family: family,
                           weekIndex: weekIndex,
                           startsOn: "2026-08-17", endsOn: "2026-08-23")
    }

    /// A reach on `day` (0 = Monday the 17th) at "HH:mm" wall-clock.
    static func reach(_ n: Int, day: Int, _ time: String,
                      _ reflection: String? = nil,
                      method: String? = "typed",
                      intercepted: Bool = true) -> WeekInstance.Reach {
        let hm = time.split(separator: ":").compactMap { Int($0) }
        var c = DateComponents()
        c.year = 2026; c.month = 8; c.day = 17 + day
        c.hour = hm[0]; c.minute = hm.count > 1 ? hm[1] : 0
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return WeekInstance.Reach(id: uuid(n), at: cal.date(from: c)!,
                                  intercepted: intercepted,
                                  reflection: reflection,
                                  inputMethod: reflection == nil ? nil : method)
    }

    static func assignments(_ pairs: [(Int, ClusterID)]) -> WeekInstance.Clusters {
        WeekInstance.Clusters(assignments: Dictionary(uniqueKeysWithValues:
            pairs.map { (uuid($0.0).uuidString.lowercased(), $0.1) }))
    }

    static func week(family: StudyFamily = .socialFeed,
                     appName: String = "Instagram",
                     reaches: [WeekInstance.Reach],
                     clusters: WeekInstance.Clusters? = nil,
                     baseline: WeekInstance.Baseline? = nil,
                     piles: [WeekInstance.Pile]? = nil,
                     quotes: WeekInstance.Quotes? = nil,
                     sort: WeekInstance.Sort? = nil,
                     closing: WeekInstance.Closing? = nil) -> WeekInstance {
        WeekInstance(schema: 1, study: study(family: family, appName: appName),
                     baseline: baseline, reaches: reaches, clusters: clusters,
                     piles: piles, quotes: quotes, sort: sort, closing: closing)
    }

    /// A deliberately flat, unremarkable week: no detector should fire.
    /// 21 reaches, 3 a day at 9:00 / 13:00 / 18:00; reasons of a steady
    /// five words spread evenly over three clusters, each cluster spread
    /// evenly over three bands.
    static func flatWeek() -> WeekInstance {
        var reaches: [WeekInstance.Reach] = []
        var pairs: [(Int, ClusterID)] = []
        let clusters: [ClusterID] = [.gap, .avoid, .share]
        var n = 0
        for day in 0..<7 {
            for (slot, time) in ["9:00", "13:00", "18:00"].enumerated() {
                n += 1
                reaches.append(reach(n, day: day, time, "five steady words every time"))
                pairs.append((n, clusters[(day + slot) % 3]))
            }
        }
        return week(reaches: reaches, clusters: assignments(pairs))
    }
}

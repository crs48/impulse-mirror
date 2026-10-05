import XCTest
import SwiftData
@testable import ImpulseMirror

/// The export's completeness contract (0093). The file went from
/// reflection-centric to reach-centric, and the promise it now makes is that
/// what a user crunches is what the store holds: every reach, worded or not,
/// with the two columns that make a wordless row legible (`intercepted`,
/// `counted`) and nothing redacted.
final class ReflectionsExportTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_756_000_000)

    /// The regression this file exists for: the old predicate kept only rows
    /// with words, so a skipped intercept and a paused slide-through — the
    /// denominator of every rate a user would want to compute — were absent.
    @MainActor
    func testAWordlessReachExports() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-600),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "wanted a break"))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-500),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-400),
                         surface: Surface.appIntent.rawValue, intercepted: false))
        try ctx.save()

        let rows = try export(ctx)
        XCTAssertEqual(rows.count, 3, "a reach without words is still a reach")

        XCTAssertTrue(rows.allSatisfy { $0["text"] != nil },
                      "every row carries the key; absence is an explicit null")
        let wordless = rows.filter { $0["text"] is NSNull }
        XCTAssertEqual(wordless.count, 2)
        for row in wordless {
            XCTAssertEqual(row["inputMethod"] as? String, ReflectionsExport.noWords,
                           "the column is total: no words reads as a value, not null")
            XCTAssertEqual(row["wordCount"] as? Int, 0)
        }

        let slidThrough = try XCTUnwrap(rows.first {
            ($0["intercepted"] as? Bool) == false
        })
        XCTAssertEqual(slidThrough["inputMethod"] as? String, ReflectionsExport.noWords,
                       "a paused slide-through shows no screen, so there are no words")
    }

    /// An empty string is not words. It trims to nothing and exports as a null
    /// `text`, the same as a row that was never answered — the export stopped
    /// filtering on `!= ""` but did not stop trimming.
    @MainActor
    func testAnEmptyReflectionExportsAsNoWords() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now, surface: Surface.appIntent.rawValue,
                         intercepted: true, reflection: "   "))
        try ctx.save()

        let row = try XCTUnwrap(try export(ctx).first)
        XCTAssertTrue(row["text"] is NSNull)
        XCTAssertEqual(row["inputMethod"] as? String, ReflectionsExport.noWords)
    }

    /// The double-counting answer (0093). Rows are never dropped for it —
    /// a session note carries real words — so the file marks them instead,
    /// using the app's one counting boundary. Sum `counted` and the export
    /// agrees with the mirror.
    @MainActor
    func testCountedMarksTheNonReachRows() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-900),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-600),
                         surface: Surface.manual.rawValue, intercepted: true,
                         reflection: "just writing"))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-300),
                         surface: Surface.closeIntent.rawValue, intercepted: true,
                         reflection: "stayed longer than I meant to"))
        try ctx.save()

        let rows = try export(ctx)
        XCTAssertEqual(rows.count, 3, "a note is kept, not dropped")
        let counted = rows.filter { ($0["counted"] as? Bool) == true }
        XCTAssertEqual(counted.count, 1)
        XCTAssertEqual(counted.first?["trigger"] as? String, "reached for app")

        let byTrigger = Dictionary(uniqueKeysWithValues: rows.compactMap { row -> (String, Bool)? in
            guard let t = row["trigger"] as? String, let c = row["counted"] as? Bool
            else { return nil }
            return (t, c)
        })
        XCTAssertEqual(byTrigger["self-started"], false)
        XCTAssertEqual(byTrigger["after closing"], false,
                       "the session's open was already counted at the time")
    }

    /// The DEBUG fabrications stay out. They are the only withheld rows, and
    /// they are not the user's data — unlike anything they wrote, which is
    /// exported in full (sensitivity went flat in 0054).
    @MainActor
    func testDemoSurfacesAreTheOnlyExclusion() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-900),
                         surface: Surface.demoSeed.rawValue, intercepted: true,
                         reflection: "seeded"))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-600),
                         surface: Surface.preview.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-300),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "the real one"))
        try ctx.save()

        let rows = try export(ctx)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?["text"] as? String, "the real one")
    }

    /// Grouping survives a rename: the catalog key is the frozen identity
    /// (0091), so an analysis keyed on `appKey` does not split a target in two
    /// when its display name changes.
    @MainActor
    func testAppKeyCarriesTheFrozenIdentity() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        target.catalogKey = "instagram"
        ctx.insert(Reach(target: target, at: now, surface: Surface.appIntent.rawValue,
                         intercepted: true))
        try ctx.save()

        let row = try XCTUnwrap(try export(ctx).first)
        XCTAssertEqual(row["appKey"] as? String, "instagram")
        XCTAssertEqual(row["app"] as? String, "Instagram")
    }

    /// The tripwire for the hand-written encoder (0093 review). `Row.encode(to:)`
    /// is written out by hand so `text` and `appKey` emit explicit nulls rather
    /// than vanishing, and the cost of that is a column the compiler no longer
    /// checks: add a field to `Row`, forget the `encode` line, and it is simply
    /// absent from every export with nothing failing. This pins the exact key
    /// set, so adding a column means updating this list on purpose.
    @MainActor
    func testTheColumnSetIsExactlyThis() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now, surface: Surface.appIntent.rawValue,
                         intercepted: true, reflection: "wanted a break",
                         inputMethod: InputMethod.typed.rawValue))
        // And a wordless row on a target with no stable identity at all — a
        // grandfathered custom one. The two nullable columns must be PRESENT as
        // nulls here, which is the whole reason the encoder is hand-written.
        let bareTarget = Target(displayName: "Custom", urlScheme: "", sortOrder: 1)
        ctx.insert(bareTarget)
        ctx.insert(Reach(target: bareTarget, at: now.addingTimeInterval(-60),
                         surface: Surface.appIntent.rawValue, intercepted: false))
        try ctx.save()

        let expected: Set<String> = ["timestamp", "app", "appKey", "text", "inputMethod",
                                     "wordCount", "trigger", "event", "intercepted",
                                     "counted", "id"]
        let rows = try export(ctx)
        XCTAssertEqual(rows.count, 2)
        for row in rows {
            XCTAssertEqual(Set(row.keys), expected,
                           "every row carries every column, nulls included")
        }

        let bare = try XCTUnwrap(rows.first { ($0["intercepted"] as? Bool) == false })
        XCTAssertTrue(bare["appKey"] is NSNull, "no catalog key, scheme, or bundle id")
        XCTAssertTrue(bare["text"] is NSNull)
    }

    // MARK: - Helpers

    @MainActor
    private func export(_ ctx: ModelContext) throws -> [[String: Any]] {
        let url = try XCTUnwrap(ReflectionsExport.write(ctx: ctx))
        defer { ReflectionsExport.cleanup() }
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(
            with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(json["schemaVersion"] as? Int, 7)
        return try XCTUnwrap(json["reaches"] as? [[String: Any]])
    }

    private func makeContext() -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @MainActor
    private func seedTarget(_ ctx: ModelContext, name: String = "Instagram") throws -> Target {
        let target = Target(displayName: name, urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)
        try ctx.save()
        return target
    }
}

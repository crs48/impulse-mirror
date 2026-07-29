import XCTest
@testable import AttentionMirror

/// The no-remnants policy, pinned (0054, Ananta): a stored review written under
/// the opens-era model is DELETED on load — never preserved, quoted, or
/// rendered — while current files load and foreign/corrupt files are skipped
/// without deletion.
@MainActor
final class ReviewStorePurgeTests: XCTestCase {

    func testPre0054ArtifactsAreDeletedCurrentFilesKeptGarbageSkipped() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("review-purge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // A pre-0054 artifact: digest apps carry the `"opens"` key and the deck
        // copy includes a walkedAway card. (Hand-built raw JSON on purpose —
        // the current model can no longer even express this shape.)
        let old = """
        {"weekEnding":"2026-07-05","generatedAt":700000000,"writer":"template",
         "digest":{"version":1,"weekEnding":"2026-07-05","firstWeek":true,
                   "apps":[{"app":"Reddit","reaches":18,"opens":11}],
                   "findings":[],"hourHistogram":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,18,0,0,0,0,0]},
         "review":{"headline":"18 reaches.","changed":[],"steady":[],
                   "noticing":"A week.","paragraph":null,
                   "cards":[{"kind":"walkedAway","title":"Walked away",
                             "caption":"You went through 11 of 18."}]},
         "viewedAt":null}
        """
        try old.data(using: .utf8)!.write(to: dir.appendingPathComponent("2026-07-05.json"))

        // A current-era file (no opens vocabulary anywhere).
        let current = """
        {"weekEnding":"2026-07-26","generatedAt":700000001,"writer":"template",
         "digest":{"version":1,"weekEnding":"2026-07-26","firstWeek":true,
                   "apps":[{"app":"Reddit","reaches":12}],
                   "findings":[],"hourHistogram":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,12,0,0,0,0,0]},
         "review":{"headline":"12 reaches.","changed":[],"steady":[],
                   "noticing":"A week.","paragraph":null},
         "viewedAt":null}
        """
        try current.data(using: .utf8)!.write(to: dir.appendingPathComponent("2026-07-26.json"))

        // A corrupt file: skipped, never deleted (transient-I/O safety).
        try Data("{corrupt".utf8).write(to: dir.appendingPathComponent("2026-07-19.json"))

        let store = ReviewStore(directory: dir)

        XCTAssertEqual(store.reviews.map(\.weekEnding), ["2026-07-26"],
                       "only the current-era review loads")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("2026-07-05.json").path),
            "the opens-era artifact is deleted — no remnants")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("2026-07-19.json").path),
            "a merely-unreadable file is kept, not destroyed")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("2026-07-26.json").path))
    }

    func testAReflectionMentioningTheWordOpensIsNotPurged() throws {
        // The purge reads STRUCTURE, not bytes; a user's own words containing
        // "opens" must never trigger deletion.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("review-purge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = """
        {"weekEnding":"2026-07-26","generatedAt":700000001,"writer":"template",
         "digest":{"version":1,"weekEnding":"2026-07-26","firstWeek":true,
                   "apps":[{"app":"Reddit","reaches":3}],
                   "findings":[],"hourHistogram":[3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
                   "reflections":["A: the app opens and I forget why I came"]},
         "review":{"headline":"3 reaches.","changed":[],"steady":[],
                   "noticing":"A week.","paragraph":null},
         "viewedAt":null}
        """
        try file.data(using: .utf8)!.write(to: dir.appendingPathComponent("2026-07-26.json"))

        let store = ReviewStore(directory: dir)
        XCTAssertEqual(store.reviews.count, 1, "user words are not the marker")
    }

    func testAnAppNamedOpensIsNotMistakenForTheOldEra() throws {
        // The byte-scan this replaced would have matched `"app" : "opens"` and
        // deleted this file on every launch, regenerating it forever. The tell
        // is a dictionary KEY (or a card `kind`), never a value the user wrote.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("review-purge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = """
        {"weekEnding":"2026-07-26","generatedAt":700000001,"writer":"template",
         "digest":{"version":1,"weekEnding":"2026-07-26","firstWeek":true,
                   "apps":[{"app":"opens","reaches":3}],
                   "findings":[],"hourHistogram":[3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]},
         "review":{"headline":"3 reaches.","changed":[],"steady":[],
                   "noticing":"A week.","paragraph":null,
                   "cards":[{"kind":"ownWords","title":"walkedAway",
                             "caption":"An app can be called anything."}]},
         "viewedAt":null}
        """
        try file.data(using: .utf8)!.write(to: dir.appendingPathComponent("2026-07-26.json"))

        let store = ReviewStore(directory: dir)
        XCTAssertEqual(store.reviews.count, 1,
                       "a value equal to the marker is still just a value")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("2026-07-26.json").path))
    }
}

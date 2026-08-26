import XCTest
@testable import ImpulseMirror

/// The golden reports: both fixtures render to committed JSON under
/// `Packs/Fixtures/`, byte-compared (the `DocumentGoldenTests` ratchet,
/// study edition). Encoding is `.sortedKeys + .prettyPrinted` and the
/// renderer is deterministic, so two renders must produce identical bytes.
///
/// Re-record after a deliberate renderer/template change:
///
///   TEST_RUNNER_RECORD_STUDY_GOLDENS=1 xcodebuild \
///     -project ImpulseMirror.xcodeproj -scheme ImpulseMirror \
///     -destination "id=<simulator>" CODE_SIGNING_ALLOWED=NO \
///     -only-testing:ImpulseMirrorTests/StudyGoldenTests test
final class StudyGoldenTests: XCTestCase {

    private static let pairs: [(fixture: String, golden: String)] = [
        ("week_instagram_dense.json", "report_instagram_dense.golden.json"),
        ("week_claude_sparse.json", "report_claude_sparse.golden.json"),
    ]

    private func encode(_ report: StudyReport) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(report), as: UTF8.self) + "\n"
    }

    func testRenderingIsByteStableAcrossTwoRenders() throws {
        let templates = try StudyTestData.templates()
        for (fixture, _) in Self.pairs {
            let week = try StudyTestData.week(fixture)
            let first = try encode(StudyRenderer.render(week: week, templates: templates))
            let second = try encode(StudyRenderer.render(week: week, templates: templates))
            XCTAssertEqual(first, second, "\(fixture): renders diverged")
        }
    }

    func testGoldenReportsByteCompare() throws {
        let templates = try StudyTestData.templates()
        for (fixture, golden) in Self.pairs {
            let week = try StudyTestData.week(fixture)
            let produced = try encode(StudyRenderer.render(week: week, templates: templates))
            let url = StudyTestData.repoURL("Packs/Fixtures/\(golden)")

            if ProcessInfo.processInfo.environment["RECORD_STUDY_GOLDENS"] != nil {
                try produced.write(to: url, atomically: true, encoding: .utf8)
                continue
            }
            guard let committed = try? String(contentsOf: url, encoding: .utf8) else {
                XCTFail("missing golden \(golden) — record with TEST_RUNNER_RECORD_STUDY_GOLDENS=1")
                continue
            }
            if produced != committed {
                XCTFail("\(golden): the rendered report changed.\n" +
                        Self.firstDifference(produced, committed))
            }
        }
    }

    /// Line and context of the first divergence — a 12 KB dump buries the
    /// one line that matters (the `DocumentGoldenTests` convention).
    private static func firstDifference(_ produced: String, _ golden: String) -> String {
        let a = Array(produced), b = Array(golden)
        var i = 0
        while i < a.count, i < b.count, a[i] == b[i] { i += 1 }
        let line = a[0..<i].filter { $0 == "\n" }.count + 1
        func context(_ chars: [Character]) -> String {
            let lower = max(0, i - 40), upper = min(chars.count, i + 60)
            return String(chars[lower..<upper]).debugDescription
        }
        return """
            first difference at line \(line):
            produced: \(context(a))
            golden:   \(context(b))
            """
    }
}

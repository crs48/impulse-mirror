import XCTest
@testable import AttentionMirror

/// The design system's *source-level* contracts (0067).
///
/// 0060 tokenised colour, type and space; 0067 swept the screens onto that
/// vocabulary and removed the system's. Every one of those removals is a thing
/// a future edit can silently undo — a stock button is the path of least
/// resistance, `Color.accentColor` is what autocomplete offers, and
/// `.buttonStyle(.plain)` is what every SwiftUI tutorial says. The goldens
/// catch a *visual* regression on the handful of screens they cover; nothing
/// caught the vocabulary drifting back on the twenty they don't.
///
/// So this reads the sources, the way `WebContractTests` reads the extension's
/// JS and `DeskContractTests` reads the desk's. Failing here is not a bug
/// report, it is a design decision being reopened: either use the token, or
/// change this test and say why in the commit.
///
/// **The two internal tools are exempt.** `ModelLabView` and `DiagnosticsView`
/// are debug surfaces, not product ones, and 0067 deliberately left them in
/// system fonts and system controls — dressing a debug table in the app's
/// typeface would make it look like something a user should read.
final class DesignVocabularyTests: XCTestCase {

    /// Debug-only surfaces, exempt by decision (see the type doc).
    private static let exempt = ["ModelLabView.swift", "DiagnosticsView.swift"]

    // MARK: - The contracts

    /// One button vocabulary (0067 tier 0). The app's primary action is
    /// `PrimaryAction`'s ink capsule; the system's blue one shipped on ten
    /// screens, including the first frame a new user ever saw.
    func testNoSystemButtonStyles() throws {
        try assertAbsent(["buttonStyle(.borderedProminent)", "buttonStyle(.bordered)"],
                         because: "use PrimaryAction / SecondaryAction — one button vocabulary (0067)")
    }

    /// Every control acknowledges touch. `.plain` strips the accent tint that
    /// would fight the token palette, but it strips the pressed state with it,
    /// which is why `.pressable` exists.
    func testNoPlainButtonStyle() throws {
        try assertAbsent(["buttonStyle(.plain)"],
                         because: "use .buttonStyle(.pressable) — .plain ships no pressed state (0067)")
    }

    /// There is no accent hue (Ananta, 2026-08-07). `Color.accentColor` with no
    /// asset override is system blue, which is the colour that fights a warm
    /// paper-and-sand palette hardest.
    func testNoSystemAccentColour() throws {
        try assertAbsent(["Color.accentColor", ".tint(.accentColor)"],
                         because: "use Tokens.emphasis, or Tokens.noticeFill for the standing alert (0067)")
    }

    /// Reduce Motion is a policy, not a per-site choice: `.motion(_:value:)`
    /// folds the check in so no call site can forget it. A bare
    /// `.animation(_:value:)` is how the app ended up with one reader of
    /// `accessibilityReduceMotion` and three sites that ignored it.
    ///
    /// `RecordingWave` is the deliberate exception and names itself here: it
    /// freezes by holding its levels still (`active: !reduceMotion`), so the
    /// animation modifier has nothing to suppress.
    func testAnimationGoesThroughTheMotionModifier() throws {
        let offenders = try scan { file, line in
            guard line.contains(".animation(") else { return false }
            return !line.contains("Motion.live")          // the waveform, see above
                && !file.hasSuffix("Motion.swift")        // the modifier's own body
                && !file.hasSuffix("PlatformCompat.swift")
        }
        XCTAssertEqual(offenders, [], """
            Bare .animation() found. Use .motion(Motion.<token>, value:), which \
            honours Reduce Motion; if the effect must SUBSTITUTE rather than be \
            removed (0005's rule), read accessibilityReduceMotion directly and \
            add the site to this test's exemptions with a comment.
            """)
    }

    // MARK: - Scanning

    /// Every shipping Swift source, minus the exempt debug surfaces.
    private func sources() throws -> [URL] {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<6 {
            let root = dir.appendingPathComponent("AttentionMirror")
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue {
                let all = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
                    .compactMap { $0 as? URL }
                    .filter { $0.pathExtension == "swift" } ?? []
                let kept = all.filter { url in
                    !Self.exempt.contains(where: { url.lastPathComponent == $0 })
                }
                if !kept.isEmpty { return kept }
            }
            dir = dir.deletingLastPathComponent()
        }
        throw XCTSkip("app sources not reachable from \(#filePath)")
    }

    /// Lines of code, with comments stripped. Without this, every doc comment
    /// that *names* a banned construct in order to explain why it is banned
    /// would fail the test that enforces it.
    private func codeLines(_ url: URL) throws -> [(number: Int, text: String)] {
        try String(contentsOf: url, encoding: .utf8)
            .components(separatedBy: .newlines)
            .enumerated()
            .map { (number: $0.offset + 1, text: $0.element) }
            .filter { !$0.text.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }

    /// `"File.swift:12  <the line>"` for every code line the predicate accepts.
    private func scan(_ matches: (_ file: String, _ line: String) -> Bool) throws -> [String] {
        var hits: [String] = []
        for url in try sources() {
            for line in try codeLines(url) where matches(url.lastPathComponent, line.text) {
                hits.append("\(url.lastPathComponent):\(line.number)  "
                            + line.text.trimmingCharacters(in: .whitespaces))
            }
        }
        return hits.sorted()
    }

    private func assertAbsent(_ needles: [String], because reason: String,
                              file: StaticString = #filePath, line: UInt = #line) throws {
        let hits = try scan { _, text in needles.contains(where: text.contains) }
        XCTAssertEqual(hits, [], "\(reason)\n" + hits.joined(separator: "\n"),
                       file: file, line: line)
    }
}

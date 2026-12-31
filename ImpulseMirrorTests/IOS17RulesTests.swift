import XCTest

/// Two rules for iOS 17 that no test on a newer iOS can see broken (0094), so
/// they are read off the code.
final class IOS17RulesTests: XCTestCase {

    /// Broken, the app freezes on the tap that opens the page.
    /// `EnvironmentReader` says why, and is the way to keep the rule.
    func testNoScreenThatPushesAPageReadsWhatChangesWithIt() throws {
        let files = try XCTUnwrap(FileManager.default.enumerator(
            at: Self.repo.appendingPathComponent("ImpulseMirror"), includingPropertiesForKeys: nil))
        var pushing: [String] = []
        var freezing: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            // A piece per type. Each begins on a line of its own, at the margin.
            let types = try String(contentsOf: file, encoding: .utf8)
                .split(separator: #/\n(?=(?:private |fileprivate |final )*(?:struct|class|enum|extension) )/#)
            for type in types {
                guard type.contains(#/\.navigationDestination\((?:item|isPresented):/#) else { continue }
                let name = String(type.prefix { $0 != "\n" })
                pushing.append(name)
                if type.contains(#/@Environment\(\\\.(?:dismiss|openURL)\)/#) { freezing.append(name) }
            }
        }
        XCTAssertGreaterThanOrEqual(pushing.count, 3, "none found, so nothing was checked")
        XCTAssertEqual(freezing, [], "these read a value that changes with the stack they push onto")
    }

    /// Broken, an automation that has to start the app first ends it instead:
    /// the first screen is built before it gets what its window was given, and
    /// asks a database it does not have.
    func testTheFirstScreenBringsItsOwnDatabase() throws {
        for app in ["ImpulseMirror/App/ImpulseMirrorApp.swift", "ImpulseMirrorMac/MacApp.swift"] {
            let code = try String(contentsOf: Self.repo.appendingPathComponent(app), encoding: .utf8)
            let window = try XCTUnwrap(
                code.firstMatch(of: #/(?m)^( *)WindowGroup[^\n]*\{\n((?:.|\n)*?)^\1\}/#), app)
            XCTAssertTrue(window.2.contains(".modelContainer(AppDatabase.shared.container)"), app)
        }
    }

    private static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
}

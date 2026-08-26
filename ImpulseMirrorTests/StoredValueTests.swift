import XCTest
@testable import ImpulseMirror

/// The values that outlive the process, pinned as literal text (0055 audit).
///
/// Every other test in the suite refers to these through the Swift symbol, on
/// BOTH sides of its assertions — so renaming a case renames the expectation
/// with it and the suite stays green while rows already written to disk start
/// meaning something else. These assertions are deliberately dumb: they spell
/// the strings out, so a rename has to come here and be argued with.
@MainActor
final class StoredValueTests: XCTestCase {

    /// Stored on every `Reach` row, and the counting rule turns on it: a
    /// `manual` reach is journaling and must never count. Rename a case and
    /// every historical row silently changes category — in the mirror, the
    /// weekly digest, the export, and the research corpus.
    func testSurfaceRawValuesAreExactlyThese() {
        XCTAssertEqual(Surface.appIntent.rawValue, "appIntent")
        XCTAssertEqual(Surface.safariExt.rawValue, "safariExt")
        XCTAssertEqual(Surface.deepLink.rawValue, "deepLink")
        XCTAssertEqual(Surface.macAppOpen.rawValue, "macAppOpen")
        XCTAssertEqual(Surface.manual.rawValue, "manual")
        XCTAssertEqual(Surface.preview.rawValue, "preview")
        XCTAssertEqual(Surface.demoSeed.rawValue, "demoSeed")
        XCTAssertEqual(Set(Surface.allCases.map(\.rawValue)).count,
                       Surface.allCases.count, "raw values must stay distinct")
    }

    /// The counting rule, stated against the stored string rather than the
    /// symbol, so it survives a rename of the enum case. "appIntentAllApps" is
    /// no case of `Surface` (0064 retired the all-apps action) but stays in the
    /// sweep as a *legacy* string: a historical row must degrade to an unknown
    /// surface that still counts, not vanish from the mirror.
    func testOnlyManualSurfacedReachesAreExcludedFromTheCount() {
        let surfaces = ["appIntent", "appIntentAllApps", "safariExt", "deepLink",
                        "macAppOpen", "manual", "preview", "demoSeed"]
        let reaches = surfaces.map { Reach(at: Date(), surface: $0, intercepted: true) }

        let counted = MirrorStats.reaches(reaches).map(\.surface)
        XCTAssertFalse(counted.contains("manual"),
                       "a reflection started from the mirror is journaling, never a reach")
        XCTAssertEqual(counted.count, surfaces.count - 1,
                       "every other surface counts, including the demo ones")
    }

    func testInputMethodRawValuesAreExactlyThese() {
        XCTAssertEqual(InputMethod.typed.rawValue, "typed")
        XCTAssertEqual(InputMethod.spoken.rawValue, "spoken")
        XCTAssertEqual(InputMethod.mixed.rawValue, "mixed")
    }

    /// Persisted inside every stored card-era review, and pinned into the
    /// bench ratchet's goldens (`decoded-review.json`, the document's Cards
    /// block). The deck is retired (0080 swap); these raw values survive with
    /// the wire types (`CardWireTypes.swift`) and go with them at WP10's
    /// bench reckoning.
    func testCardKindRawValuesAreExactlyThese() {
        XCTAssertEqual(CardKind.essay.rawValue, "essay")
        XCTAssertEqual(CardKind.topApp.rawValue, "topApp")
        XCTAssertEqual(CardKind.clock.rawValue, "clock")
        XCTAssertEqual(CardKind.ownWords.rawValue, "ownWords")
        XCTAssertEqual(CardKind.archetype.rawValue, "archetype")
        XCTAssertEqual(CardKind.allCases.count, 5, "the deck is five kinds (0054)")
    }

    /// Also persisted per stored review, and doubles as the displayed label.
    func testArchetypeRawValuesAreExactlyThese() {
        XCTAssertEqual(Set(Archetype.allCases.map(\.rawValue)), [
            "Midnight Scroller", "Morning Checker", "Boredom Artist",
            "Channel Surfer", "Creature of Habit", "The Ghost",
            "One App Wonder", "The Regular", "Free Spirit",
            "Repeat Customer", "Weekend Warrior",
        ])
    }

    /// The web match scope crosses into the extension's JavaScript, which
    /// compares against its own hardcoded string.
    func testWebMatchScopeValuesAreExactlyThese() {
        XCTAssertEqual(WebMatchScope.domain, "domain")
        XCTAssertEqual(WebMatchScope.page, "page")
    }

    /// Wire and file format versions. Each is a promise to something outside
    /// this process: the corpus server, and whatever reads a user's export.
    func testFormatVersionsAreExactlyThese() {
        XCTAssertEqual(ResearchPayload(week: "2026-W30", appVersion: "0.1.0",
                                       platform: .iOS, cells: []).schema, 4,
                       "the server's zod schema pins the literal 4 (0061: cells "
                       + "gained a category so dating and news can bucket on device)")
    }

    /// Consent keys ARE the stored UserDefaults keys: change a raw value and a
    /// user's explicit opt-out silently reverts to the default.
    func testTelemetryConsentKeysAreExactlyThese() {
        XCTAssertEqual(TelemetryScope.operational.rawValue, "telemetry.operational")
        XCTAssertEqual(TelemetryScope.product.rawValue, "telemetry.product")
        XCTAssertEqual(TelemetryScope.research.rawValue, "telemetry.research")
    }

    /// The Pro beta gate's two ends of two channels (0075). Rename the
    /// UserDefaults key and every unlocked device silently relocks; rename the
    /// Info.plist key and `project.yml`'s `ProBetaCodeHash:` line feeds a key
    /// nobody reads — a permanently locked build that looks configured.
    func testProBetaKeysAreExactlyThese() {
        XCTAssertEqual(ProBeta.storageKey, "proBeta.unlocked")
        XCTAssertEqual(ProBeta.infoPlistKey, "ProBetaCodeHash")
    }
}

/// The upgrade sweep (0055). Both of these keys record work already done, so
/// dropping them costs something real: a re-examined week can now mean a paid
/// model request, and a re-contributed week double-counts one device inside the
/// corpus's k-anonymity gate.
@MainActor
final class LegacyCarryForwardTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "legacy.carry.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// 0056 — the array became a `ReviewOutbox`, so the carry-across is now two
    /// hops: the pre-0055 singular key into the array, and the array into the
    /// outbox. Both matter for the same reason — a settled week that comes back
    /// unsettled is a paid model request the upgrade should not make.
    func testAConsideredWeekSurvivesBothKeyRenames() {
        defaults.set(["2026-07-19"], forKey: ReviewOutbox.legacyConsideredKey)
        let outbox = ReviewOutbox(defaults: defaults)
        XCTAssertFalse(outbox.isSettled("2026-07-19"))

        outbox.carryAcross()

        XCTAssertTrue(outbox.isSettled("2026-07-19"),
                      "the week stays settled, so the upgrade does not re-generate it")
        XCTAssertNil(defaults.stringArray(forKey: ReviewOutbox.legacyConsideredKey),
                     "the pre-0056 key is removed once read across")
    }

    func testCarryingAcrossTwiceIsANoOp() {
        defaults.set(["2026-07-19"], forKey: ReviewOutbox.legacyConsideredKey)
        let outbox = ReviewOutbox(defaults: defaults)
        outbox.carryAcross()
        outbox.carryAcross()
        XCTAssertEqual(outbox.records.count, 1)
    }

    func testAContributedWeekSurvivesTheKeyRename() {
        defaults.set("2026-W29", forKey: "research.lastContributedWeek")
        XCTAssertFalse(ResearchContribution.contributed("2026-W29", defaults))

        ResearchContribution.markContributed("2026-W29", defaults)

        XCTAssertTrue(ResearchContribution.contributed("2026-W29", defaults),
                      "the corpus must not receive this device-week twice")
    }

    func testContributedCarryForwardTwiceIsANoOp() {
        ResearchContribution.markContributed("2026-W29", defaults)
        ResearchContribution.markContributed("2026-W29", defaults)

        XCTAssertEqual(defaults.stringArray(forKey: ResearchContribution.contributedWeeksKey), ["2026-W29"])
    }

    // MARK: - WP10's final greps, pinned (things likely to regress)

    /// Every Swift source under ImpulseMirror/, recursively — the sweep's
    /// scan surface. Repo-relative via `#filePath` (the ReportGoldens
    /// pattern), so this runs anywhere the repo is checked out.
    private func appSources() throws -> [URL] {
        let root = StudyTestData.repoURL("ImpulseMirror")
        let files = FileManager.default
            .enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        XCTAssertGreaterThan(files.count, 50, "the source walk found too little to be real")
        return files
    }

    /// Code lines only: comment lines narrate history ("the subscription",
    /// a quoted "$14.99" in a doc comment's warning) and are exempt; a
    /// quoted match on a code line is (or feeds) something a user can see.
    private func codeLines(of source: String) -> [String] {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }

    /// No subscription vocabulary in any user-facing STRING LITERAL (WP10:
    /// the subscription is deleted; the word must not creep back into copy).
    func testNoSubscriptionVocabularyInAppStringLiterals() throws {
        let literal = try NSRegularExpression(pattern: #""[^"]*[sS]ubscri[^"]*""#)
        for file in try appSources() {
            for line in codeLines(of: try String(contentsOf: file, encoding: .utf8)) {
                let range = NSRange(line.startIndex..., in: line)
                if let match = literal.firstMatch(in: line, range: range) {
                    XCTFail("\(file.lastPathComponent) puts subscription vocabulary on screen: "
                            + (line as NSString).substring(with: match.range))
                }
            }
        }
    }

    /// No hardcoded price in any string literal, app-wide (0082: prices come
    /// from `Product.price` at render time, so an ASC price change must not
    /// orphan a string). The funnel suite pins its own sources including
    /// comments; this is the wider net over what could reach a screen.
    func testNoHardcodedPriceInAppStringLiterals() throws {
        let literal = try NSRegularExpression(
            pattern: #""[^"]*\$[0-9]+\.[0-9]{2}[^"]*""#)
        for file in try appSources() {
            for line in codeLines(of: try String(contentsOf: file, encoding: .utf8)) {
                let range = NSRange(line.startIndex..., in: line)
                if let match = literal.firstMatch(in: line, range: range) {
                    XCTFail("\(file.lastPathComponent) hardcodes a price: "
                            + (line as NSString).substring(with: match.range))
                }
            }
        }
    }

    /// The deleted subscription's types stay deleted (WP10). Usage-shaped
    /// tokens on code lines only, because doc comments legitimately narrate
    /// the deletion by name; constructing or reaching into one of these is
    /// what must never come back.
    func testTheDeletedSubscriptionTypesStayDeleted() throws {
        let banned = ["SubscriptionSnapshot(", "EntitlementState.shared",
                      "SubscriptionSettingsSection(", "PaywallView(",
                      "Transaction.currentEntitlements"]
        for file in try appSources() {
            for line in codeLines(of: try String(contentsOf: file, encoding: .utf8)) {
                for token in banned where line.contains(token) {
                    XCTFail("\(file.lastPathComponent) references the deleted \(token)")
                }
            }
        }
    }
}

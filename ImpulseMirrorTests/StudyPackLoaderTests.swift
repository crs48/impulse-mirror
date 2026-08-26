import XCTest
@testable import ImpulseMirror

/// The on-device pack loader (0083 WP5), held against the LAB RESOLVER'S
/// semantics — `lab/src/packs/resolve.ts` is the law this file re-states, and
/// the gold-pack expectations below are hand-derived from that law over the
/// frozen gold inputs. lab/ is read-only to this package, so the sync is
/// pinned values rather than a shared runtime: if either side changes what
/// the gold pack resolves to, one of these suites goes red.
@MainActor
final class StudyPackLoaderTests: XCTestCase {

    private var repo: StudyPackLibrary!

    override func setUp() {
        super.setUp()
        repo = StudyPackLibrary(baseURL: StudyTestData.repoURL("Packs"))
    }

    // MARK: - The gold pack, resolved (the lab-semantics sync)

    /// social_feed ⊕ instagram, every merged field — resolve.ts's output for
    /// the same inputs, law for law: overlay prompt wins (absent here, so the
    /// family's D1 wording fills), swaps replace by id in place, extras
    /// union, frame_line overlay-over-family, noun defaults for the verbs the
    /// overlay leaves out.
    func testGoldPackResolvesWithTheLabResolversSemantics() throws {
        let pack = try repo.resolvePack(id: "instagram", appName: "ignored")

        XCTAssertEqual(pack.packId, "instagram")
        XCTAssertEqual(pack.family, .socialFeed)
        XCTAssertEqual(pack.label, "Social feeds")
        XCTAssertEqual(pack.source, .overlay)
        XCTAssertTrue(pack.featured)

        XCTAssertEqual(pack.noun,
                       StudyPack.Noun(app: "Instagram", open: "open",
                                      session: "scroll", feed: "feed"),
                       "overlay nouns win; unset verbs take the resolver's defaults")
        XCTAssertEqual(pack.pickerSubtitle, "your Instagram habit")
        XCTAssertEqual(pack.prompt,
                       "What sensation or thought brought you to Instagram right now?",
                       "no overlay prompt, so the family's D1 wording fills")
        XCTAssertEqual(pack.frameLine, "Your algorithm this week",
                       "overlay frame_line wins over the family's")

        XCTAssertEqual(pack.baselineQuestions.map(\.id),
                       ["close_feeling", "hoping_to_find", "one_change"],
                       "a swap keeps its position — the id names the semantic slot")
        XCTAssertEqual(pack.baselineQuestions[0].text,
                       "When you close Instagram, how do you usually feel?")
        XCTAssertEqual(pack.baselineQuestions[1].text,
                       "What do you go there hoping to find: people, escape, inspiration, something else?",
                       "the overlay's swap replaced the family wording")
        XCTAssertEqual(pack.baselineQuestions[2].text,
                       "If this week changed one thing about you and Instagram, what would you want it to be?")

        XCTAssertEqual(pack.taxonomyExtra, ["status", "close_friends", "create"])
        XCTAssertEqual(pack.sharperQuestions,
                       [.avoid: "avoiding what?",
                        .blank: "what was your thumb looking for?"],
                       "the family's sharper map rides through (no overlay override exists)")
    }

    /// The no-overlay path: family defaults + noun swaps (0078). Both id
    /// shapes resolve — the explicit `<family>_default` the picker mints, and
    /// a bare family id.
    func testFamilyDefaultResolvesForAnUnknownApp() throws {
        for packId in ["social_feed_default", "social_feed"] {
            let pack = try repo.resolvePack(id: packId, appName: "Threads")
            XCTAssertEqual(pack.packId, "social_feed_default", packId)
            XCTAssertEqual(pack.source, .familyDefault)
            XCTAssertFalse(pack.featured)
            XCTAssertEqual(pack.pickerSubtitle, "your Threads habit")
            XCTAssertEqual(pack.prompt,
                           "What sensation or thought brought you to Threads right now?")
            XCTAssertEqual(pack.frameLine, "Your feed this week",
                           "the family's own frame line — no overlay to win")
            XCTAssertEqual(pack.noun.session, "session", "verbs stay generic")
            XCTAssertEqual(pack.sharperQuestions[.avoid], "avoiding what?")
        }
    }

    func testAnUnknownPackIdThrowsNotFound() {
        XCTAssertThrowsError(try repo.resolvePack(id: "flurble", appName: "Flurble")) {
            XCTAssertEqual($0 as? StudyPackError, .notFound(packId: "flurble"))
        }
    }

    // MARK: - The merge law's edges (resolve.ts's throws, mirrored)

    private func family(_ json: String) throws -> FamilyPackFile {
        try JSONDecoder().decode(FamilyPackFile.self, from: Data(json.utf8))
    }

    private func overlay(_ json: String) throws -> OverlayPackFile {
        try JSONDecoder().decode(OverlayPackFile.self, from: Data(json.utf8))
    }

    private var minimalFamily: String {
        """
        {"kind":"family","id":"social_feed","label":"Social feeds",
         "picker_subtitle_pattern":"your {app} habit",
         "prompt":"Why {app} right now?",
         "baseline_questions":[
           {"id":"q1","text":"Closing {app}, how do you feel?"},
           {"id":"q2","text":"Hoping to find?"},
           {"id":"q3","text":"One change?"}],
         "taxonomy_extra":["status"]}
        """
    }

    func testAnOverlayDeclaringAnotherFamilyThrows() throws {
        let fam = try family(minimalFamily)
        let over = try overlay(
            #"{"kind":"overlay","id":"x","family":"video","noun":{"app":"X"},"picker_subtitle":"your {app} habit"}"#)
        XCTAssertThrowsError(try StudyPackResolver.resolve(family: fam, overlay: over)) {
            XCTAssertEqual($0 as? StudyPackError,
                           .familyMismatch(overlay: "x", declares: "video",
                                           resolvedAgainst: "social_feed"))
        }
    }

    func testASwapAgainstAnUnknownQuestionIdThrows() throws {
        let fam = try family(minimalFamily)
        let over = try overlay("""
            {"kind":"overlay","id":"x","family":"social_feed","noun":{"app":"X"},
             "picker_subtitle":"your {app} habit",
             "baseline_swaps":[{"replaces":"nope",
               "question":{"id":"nope","text":"?"}}]}
            """)
        XCTAssertThrowsError(try StudyPackResolver.resolve(family: fam, overlay: over)) {
            XCTAssertEqual($0 as? StudyPackError,
                           .unknownSwap(overlay: "x", replaces: "nope"))
        }
    }

    /// Slot-or-die: an unfillable slot is a THROW, never shipped text — the
    /// `{`-leak rule, loader edition.
    func testAnUnknownSlotThrowsInsteadOfShipping() throws {
        let fam = try family(minimalFamily.replacingOccurrences(
            of: "your {app} habit", with: "your {gizmo} habit"))
        XCTAssertThrowsError(
            try StudyPackResolver.familyDefault(family: fam, appName: "X")) {
            XCTAssertEqual($0 as? StudyPackError,
                           .unfilledSlot(slot: "gizmo", text: "your {gizmo} habit"))
        }
    }

    /// The latent overlay-over-family rule for sharper_questions (whole-map,
    /// the frame_line precedent). The frozen schema does not let an overlay
    /// carry the field yet — this pins what happens the day it does.
    func testAnOverlaySharperMapReplacesTheFamilysWholeMap() throws {
        let fam = try family(minimalFamily.replacingOccurrences(
            of: #""taxonomy_extra":["status"]}"#,
            with: #""taxonomy_extra":["status"],"sharper_questions":{"avoid":"avoiding what?","blank":"looking for?"}}"#))
        let over = try overlay("""
            {"kind":"overlay","id":"x","family":"social_feed","noun":{"app":"X"},
             "picker_subtitle":"your {app} habit",
             "sharper_questions":{"avoid":"dodging what, exactly?"}}
            """)
        let pack = try StudyPackResolver.resolve(family: fam, overlay: over)
        XCTAssertEqual(pack.sharperQuestions, [.avoid: "dodging what, exactly?"],
                       "whole-map override: the family's blank entry does not leak through")
    }

    // MARK: - The bundle (production loading, proved against the built app)

    /// `project.yml` ships Packs/ as folder references; the host app's bundle
    /// must therefore resolve the gold pack and the templates exactly as the
    /// repo tree does — this is the test that catches a resource edit going
    /// missing from the project.
    func testTheBundledLibraryResolvesTheGoldPackAndTemplates() throws {
        let bundled = try XCTUnwrap(StudyPackLibrary.bundled,
                                    "the host app bundle has a resource root")
        let pack = try bundled.resolvePack(id: "instagram", appName: "ignored")
        XCTAssertEqual(pack, try repo.resolvePack(id: "instagram", appName: "ignored"),
                       "bundle and repo are the same tree, resolved identically")
        XCTAssertNotNil(try? bundled.templates(),
                        "Templates/templates.json rides in the bundle")
        XCTAssertNotNil(try? bundled.fixtureWeek("week_instagram_dense.json"),
                        "the demo study's narrative (gate D4) rides in the bundle")
    }

    // MARK: - Threading into the renderer (the Wave 1 retro amendment)

    /// A less-sorted cluster with no hour link and a pack `sharper_questions`
    /// entry now gets its door; without the map the renderer omits it exactly
    /// as before (slot-or-die), which is what keeps the committed goldens
    /// byte-identical under the default parameter.
    func testSharperQuestionsFillTheDoorsSection() throws {
        let templates = try StudyTestData.templates()
        // Nine avoid reaches spread across three bands (no 80% link), sorted
        // "less"; a few gap reaches so avoid is not the only thread.
        var reaches: [WeekInstance.Reach] = []
        var pairs: [(Int, ClusterID)] = []
        var n = 0
        for day in 0..<3 {
            for time in ["9:00", "13:00", "19:00"] {
                n += 1
                reaches.append(StudyTestData.reach(n, day: day, time, "avoiding the draft again"))
                pairs.append((n, .avoid))
            }
            n += 1
            reaches.append(StudyTestData.reach(n, day: day, "8:00", "waiting for coffee"))
            pairs.append((n, .gap))
        }
        let week = StudyTestData.week(
            reaches: reaches,
            clusters: StudyTestData.assignments(pairs),
            sort: WeekInstance.Sort(outcomes: ["avoid": .less]))

        let with = StudyRenderer.render(week: week, templates: templates,
                                        sharperQuestions: [.avoid: "avoiding what?"])
        let doors = try XCTUnwrap(with.sections.first { $0.key == .doors })
        let door = doors.blocks?.first { $0.templateID == "doors.sharper_question" }
        XCTAssertEqual(door?.slots?["sharper"], "avoiding what?")
        XCTAssertTrue(door?.text.contains("\"avoiding what?\"") == true,
                      "the pack's wording lands verbatim, quoted")

        let without = StudyRenderer.render(week: week, templates: templates)
        let bare = without.sections.first { $0.key == .doors }
        XCTAssertNil(bare?.blocks?.first { $0.templateID == "doors.sharper_question" },
                     "no map, no door — the pre-WP5 rendering, unchanged")
    }
}

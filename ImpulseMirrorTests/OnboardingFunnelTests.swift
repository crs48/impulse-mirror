import XCTest
import SwiftData
import SwiftUI
@testable import ImpulseMirror

/// The onboarding funnel's non-visual contracts (0082, 0083 WP8): the
/// pack-data picker, the demo's zero-persistence quarantine, the baseline's
/// adoption at purchase, the tier display logic, the step-5 skip, and the
/// copy laws (lint walk, no hardcoded prices).
@MainActor
final class OnboardingFunnelTests: XCTestCase {

    /// The repo's pack tree, the `StudyTestData` way — identical content to
    /// the bundled library the app reads.
    private var library: StudyPackLibrary {
        StudyPackLibrary(baseURL: StudyTestData.repoURL("Packs"))
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func makeTarget(_ ctx: ModelContext,
                            _ name: String = "Instagram") -> Target {
        let target = Target(displayName: name, urlScheme: "\(name.lowercased())://")
        ctx.insert(target)
        return target
    }

    // MARK: - The picker's featured list is pack data (0082 finding 6)

    /// Membership comes from the overlays' own `featured` flags — read
    /// straight off the pack files here, so the catalog cannot drift from
    /// the data it claims to render — and the order is the design's 1a
    /// ordering.
    func testFeaturedMembershipComesFromPackData() throws {
        let appsDir = StudyTestData.repoURL("Packs/Apps")
        let files = try FileManager.default.contentsOfDirectory(
            at: appsDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        var declaredFeatured: Set<String> = []
        for file in files {
            let overlay = try JSONDecoder().decode(OverlayPackFile.self,
                                                   from: Data(contentsOf: file))
            if overlay.featured == true { declaredFeatured.insert(overlay.id) }
        }

        let catalog = StudyCatalog.load(library: library)
        XCTAssertEqual(Set(catalog.featured.map(\.packId)), declaredFeatured,
                       "the featured row must be exactly the overlays that declare featured: true")
    }

    /// The design order (1a): Instagram, Reddit, X, YouTube, TikTok, Hinge.
    /// Pinned against today's pack data; a new featured overlay lands after
    /// these (alphabetically), never silently reshuffles them.
    func testFeaturedOrderMatchesTheDesign() {
        let catalog = StudyCatalog.load(library: library)
        XCTAssertEqual(catalog.featured.map(\.packId),
                       ["instagram", "reddit", "x", "youtube", "tiktok", "hinge"])
        // And every featured app resolves to a real registry entry — a
        // renamed catalog app would silently vanish from the funnel's most
        // important screen.
        for app in catalog.featured {
            XCTAssertFalse(app.entry.scheme.isEmpty, "\(app.name) lost its scheme")
        }
    }

    // MARK: - The catalog is a pack-coverage contract

    /// Every app the sheet offers must resolve to a validated pack — overlay
    /// or family default — with the D1 prompt filled and three baseline
    /// questions. This is 1b's promise ("every app we support") made a test.
    func testEveryCatalogAppResolvesToAPack() throws {
        let catalog = StudyCatalog.load(library: library)
        XCTAssertFalse(catalog.apps.isEmpty)
        for app in catalog.apps {
            let choice = catalog.choice(for: app, library: library)
            let resolved = try XCTUnwrap(choice, "\(app.name) (\(app.packId)) does not resolve")
            XCTAssertFalse(resolved.pack.prompt.isEmpty)
            XCTAssertFalse(resolved.pack.prompt.contains("{"),
                           "\(app.name)'s prompt leaks a slot")
            XCTAssertTrue(resolved.pack.prompt.contains(app.name)
                          || resolved.pack.prompt.lowercased().contains("right now"),
                          "\(app.name)'s prompt reads wrong: \(resolved.pack.prompt)")
            XCTAssertEqual(resolved.baselineQuestions.count, 3,
                           "\(app.name) must carry exactly three baseline questions")
        }
    }

    /// Only family-mapped categories enter the funnel: a music app is
    /// interceptable but not studyable, and offering it would promise a pack
    /// that does not exist.
    func testUnmappedCategoriesStayOutOfTheCatalog() {
        let catalog = StudyCatalog.load(library: library)
        if let spotify = SchemeRegistry.known.first(where: { $0.name == "Spotify" }) {
            XCTAssertNil(StudyCatalog.family(for: spotify.category))
            XCTAssertNil(catalog.app(named: "Spotify"),
                         "no pack family reads music apps; the catalog must not offer one")
        }
        for section in catalog.sections {
            XCTAssertNotNil(StudyCatalog.family(for: section.category)
                            ?? section.apps.first?.family,
                            "\(section.category) section with no family")
        }
    }

    /// The overlay-id normalization the catalog matches files by.
    func testOverlayIdNormalization() {
        XCTAssertEqual(StudyCatalog.overlayId(for: "X"), "x")
        XCTAssertEqual(StudyCatalog.overlayId(for: "iMessage"), "imessage")
        XCTAssertEqual(StudyCatalog.overlayId(for: "ChatGPT"), "chatgpt")
        XCTAssertEqual(StudyCatalog.overlayId(for: "Prime Video"), "primevideo")
    }

    // MARK: - Step 3 → step 4: the baseline is adopted at purchase

    /// The funnel's central data move (0082 finding 3): answers recorded
    /// before purchase live unattached; `startFunnelStudy` mints the study
    /// AND adopts them, so the report's `answers_echo` reads the week
    /// against the words given before money.
    func testStartFunnelStudyAdoptsTheUnattachedBaseline() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        try store.recordBaselineAnswer(slot: 0, questionId: "close_feeling",
                                       text: "honestly a little worse",
                                       inputMethod: "typed", study: nil)
        try store.recordBaselineAnswer(slot: 2, questionId: "one_change",
                                       text: "less autopilot",
                                       inputMethod: "spoken", study: nil)

        let target = makeTarget(ctx)
        let study = try store.startFunnelStudy(target: target,
                                               packId: "instagram",
                                               purchaseTxnId: "txn-1")

        let survey = try XCTUnwrap(study.entrySurvey, "the baseline was not adopted")
        XCTAssertEqual(survey.answer1, "honestly a little worse")
        XCTAssertEqual(survey.answer3, "less autopilot")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<EntrySurvey>()), 1,
                       "adoption re-homes the row; it must not copy it")
        XCTAssertEqual(study.stateKind, .purchased)
        XCTAssertTrue(store.containsStudy(purchaseTxnId: "txn-1"))
    }

    /// "Later" with zero answers: no unattached row exists, and the study
    /// simply starts without one — never an empty survey row.
    func testStartFunnelStudyWithoutAnswersAdoptsNothing() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        let study = try store.startFunnelStudy(target: makeTarget(ctx),
                                               packId: "instagram",
                                               purchaseTxnId: nil)
        XCTAssertNil(study.entrySurvey)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<EntrySurvey>()), 0)
    }

    /// A past study's survey stays its own: only UNATTACHED rows are
    /// adoptable, so a repeat study cannot steal week 1's baseline.
    func testAdoptionNeverStealsAnAttachedSurvey() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        try store.recordBaselineAnswer(slot: 0, questionId: "close_feeling",
                                       text: "week one words",
                                       inputMethod: "typed", study: nil)
        let first = try store.startFunnelStudy(target: makeTarget(ctx),
                                               packId: "instagram",
                                               purchaseTxnId: "txn-1")
        first.state = StudyState.archived.rawValue
        try ctx.save()

        let second = try store.startFunnelStudy(target: makeTarget(ctx, "Reddit"),
                                                packId: "reddit",
                                                purchaseTxnId: "txn-2")

        XCTAssertNil(second.entrySurvey, "week 2 must not inherit week 1's words")
        XCTAssertEqual(first.entrySurvey?.answer1, "week one words")
    }

    /// The crash-window healer's lookup: the vault's transaction either
    /// already minted a study (do not mint again) or it did not (mint now).
    func testContainsStudyMatchesOnTheTransaction() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        XCTAssertFalse(store.containsStudy(purchaseTxnId: "txn-9"))
        try store.startFunnelStudy(target: makeTarget(ctx),
                                   packId: "instagram", purchaseTxnId: "txn-9")
        XCTAssertTrue(store.containsStudy(purchaseTxnId: "txn-9"))
        XCTAssertFalse(store.containsStudy(purchaseTxnId: "txn-10"))
    }

    // MARK: - Step 5: the verified fire, and the skip

    func testStudyAwaitingAutomationStateMatrix() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        let target = makeTarget(ctx)
        let study = try store.start(target: target, packId: "instagram")
        let other = UUID()

        XCTAssertTrue(store.studyAwaitingAutomation(targetId: target.id),
                      "purchased awaits the fire")
        XCTAssertFalse(store.studyAwaitingAutomation(targetId: other),
                       "another app's fire is not this study's verification")

        study.state = StudyState.configured.rawValue
        try ctx.save()
        XCTAssertTrue(store.studyAwaitingAutomation(targetId: target.id),
                      "configured-but-killed still awaits its begin")

        study.state = StudyState.active.rawValue
        try ctx.save()
        XCTAssertFalse(store.studyAwaitingAutomation(targetId: target.id),
                       "an active study is past verification")

        study.state = StudyState.reportReady.rawValue
        try ctx.save()
        XCTAssertFalse(store.studyAwaitingAutomation(targetId: target.id),
                       "a demo/history row never awaits automation")
    }

    /// The verified fire begins the week: purchased chains through configured
    /// to active with a day-aligned window, so the triggering reach itself
    /// counts (0082: day 0 begins at verification).
    func testTheVerifiedFireBeginsThePurchasedStudy() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        let target = makeTarget(ctx)
        let study = try store.start(target: target, packId: "instagram")

        let now = Date()
        store.beginStudyForVerifiedAutomation(targetId: target.id, now: now)

        XCTAssertEqual(study.stateKind, .active)
        let day0 = Calendar.current.startOfDay(for: now)
        XCTAssertEqual(study.startsAt, day0)
        XCTAssertEqual(study.endsAt,
                       Calendar.current.date(byAdding: .day, value: 7, to: day0))
        XCTAssertEqual(store.scope(forTarget: target.id, at: now), .active,
                       "the fire that verified is day 0's first intercept")
    }

    /// Idempotent, and quiet about state it does not own.
    func testBeginForVerifiedAutomationIsIdempotentAndScoped() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        let target = makeTarget(ctx)
        let study = try store.start(target: target, packId: "instagram")

        store.beginStudyForVerifiedAutomation(targetId: UUID())
        XCTAssertEqual(study.stateKind, .purchased, "a stranger's fire moves nothing")

        store.beginStudyForVerifiedAutomation(targetId: target.id)
        let firstWindow = study.startsAt
        store.beginStudyForVerifiedAutomation(targetId: target.id)
        XCTAssertEqual(study.stateKind, .active)
        XCTAssertEqual(study.startsAt, firstWindow, "a second fire must not restart the week")
    }

    /// The step-5 skip (0082 finding 2's gift): a target whose automation has
    /// already fired needs no walk — purchase → active in one move. This is
    /// the store half the purchase step's `handOff` runs on.
    func testAVerifiedTargetSkipsStepFive() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        let target = makeTarget(ctx)
        AutomationVerification.recordFired(targetId: target.id)
        defer { AutomationVerification.forget(targetId: target.id) }

        let study = try store.startFunnelStudy(target: target,
                                               packId: "instagram",
                                               purchaseTxnId: "txn-1")
        XCTAssertTrue(AutomationVerification.hasFired(targetId: target.id))
        XCTAssertTrue(store.studyAwaitingAutomation(targetId: target.id))
        store.beginStudyForVerifiedAutomation(targetId: target.id)
        XCTAssertEqual(study.stateKind, .active,
                       "an already-verified automation means no step 5 and an immediate day 0")
    }

    // MARK: - Step 4: tier display logic (mock prices, never StoreKit)

    func testFirstTierDisplayNamesBothPrices() throws {
        let display = try XCTUnwrap(PurchaseDisplay.make(
            tier: .first, firstPrice: "$X.01", repeatPrice: "$Y.02"))
        XCTAssertEqual(display.price, "$X.01")
        XCTAssertTrue(display.cta.contains("$X.01"))
        XCTAssertTrue(display.cta.contains("Week 1"))
        let repeatLine = try XCTUnwrap(display.repeatLine)
        XCTAssertTrue(repeatLine.contains("$Y.02"),
                      "the repeat price is a representation made at first purchase")
        XCTAssertTrue(repeatLine.contains("Nothing auto-renews"))
    }

    /// A missing repeat price drops the promise, never invents a number —
    /// but the anti-subscription line stays, because it is true regardless.
    func testFirstTierWithoutARepeatPriceDropsThePromiseOnly() throws {
        let display = try XCTUnwrap(PurchaseDisplay.make(
            tier: .first, firstPrice: "$X.01", repeatPrice: nil))
        XCTAssertEqual(display.repeatLine, FunnelCopy.repeatLineBare)
        XCTAssertFalse(display.repeatLine?.contains("Liked it") ?? true)
    }

    /// Equal prices (2026-08-28: the first study dropped to the repeat
    /// price) make "Future studies are $X" redundant under an $X card — the
    /// line keeps only its no-auto-renewal job.
    func testFirstTierWithEqualPricesKeepsOnlyTheReassurance() throws {
        let display = try XCTUnwrap(PurchaseDisplay.make(
            tier: .first, firstPrice: "$X.01", repeatPrice: "$X.01"))
        XCTAssertEqual(display.repeatLine, FunnelCopy.repeatLineBare)
    }

    func testRepeatTierDisplayUsesTheRepeatPrice() throws {
        let display = try XCTUnwrap(PurchaseDisplay.make(
            tier: .repeat, firstPrice: "$X.01", repeatPrice: "$Y.02"))
        XCTAssertEqual(display.price, "$Y.02")
        XCTAssertTrue(display.cta.contains("$Y.02"))
        XCTAssertFalse(display.cta.contains("Week 1"),
                       "a repeat buyer is not starting week 1")
        XCTAssertEqual(display.repeatLine, FunnelCopy.repeatLineBare)
    }

    /// No price, no paywall: the display refuses rather than guessing, which
    /// is what routes the view to its store-unavailable state.
    func testAMissingPriceRefusesToDisplay() {
        XCTAssertNil(PurchaseDisplay.make(tier: .first,
                                          firstPrice: nil, repeatPrice: "$Y.02"))
        XCTAssertNil(PurchaseDisplay.make(tier: .repeat,
                                          firstPrice: "$X.01", repeatPrice: nil))
    }

    // MARK: - The SAMPLE peek (gate D3)

    /// The peek renders from the dense golden through the report model, and
    /// its quote is the share card's USER-PICKED verbatim title — never an
    /// archetype, never the board's persona name.
    func testSamplePeekTitleIsTheUsersQuoteNeverAnArchetype() throws {
        let model = try XCTUnwrap(SampleReportPeek.goldenModel(library: library))
        XCTAssertEqual(model.appName, "Instagram")
        XCTAssertEqual(model.byDay.count, 7, "the bar chart is the week's real by-day counts")
        XCTAssertFalse(model.quote.isEmpty)
        XCTAssertFalse(model.quote.contains("Midnight Correspondent"),
                       "D3: no generated or curated persona names anywhere")

        // And it really is the golden's share-card title slot, verbatim.
        let url = StudyTestData.repoURL("Packs/Fixtures/report_instagram_dense.golden.json")
        let document = try JSONDecoder().decode(StudyReport.self,
                                                from: Data(contentsOf: url))
        let share = try XCTUnwrap(document.sections.first { $0.key == .shareCard })
        let title = try XCTUnwrap(share.blocks?.first { $0.templateID == "share_card.title" })
        XCTAssertEqual(model.quote, title.slots?["title_quote"])
    }

    // MARK: - The demo narrative (1e)

    /// One story everywhere: the count screen's cards and its headline both
    /// derive from `DemoSeed.demoDay`, so copy and cards cannot drift.
    func testTheDemoDayIsFourMomentsEndingInTheOpenQuestion() {
        XCTAssertEqual(DemoSeed.demoDay.count, 4)
        XCTAssertEqual(DemoSeed.demoDay.filter(\.pending).count, 1)
        XCTAssertEqual(DemoSeed.demoDay.last?.pending, true,
                       "the open question is tonight, at the end of the day")
        XCTAssertEqual(DemoSeed.demoDay.map(\.time),
                       ["8:14 AM", "12:36 PM", "2:47 PM", "?"])
        XCTAssertTrue(FunnelCopy.countHeadline("Instagram",
                                               times: DemoSeed.demoDay.count)
            .contains("4 times"))
    }

    // MARK: - The request-an-app door

    func testRequestAppDraftsTheSupportEmail() throws {
        let url = try XCTUnwrap(RequestApp.mailURL(appName: "  Marginalia  "))
        let s = url.absoluteString
        XCTAssertTrue(s.hasPrefix("mailto:\(BugReport.supportAddress)"))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let body = components.queryItems?.first { $0.name == "body" }?.value
        XCTAssertTrue(try XCTUnwrap(body).contains("Marginalia"),
                      "the searched name is the prefill")
        let subject = components.queryItems?.first { $0.name == "subject" }?.value
        XCTAssertEqual(subject, FunnelCopy.requestSubject)
    }

    // MARK: - Copy laws

    /// Every funnel string through the report lint's own vocabulary — same
    /// token list, same padded-substring matching (`SurveyClosingCopyLintTests`'
    /// pattern), plus the em-dash, separator, and slot-leak bans.
    func testFunnelCopyPassesTheLintWalk() {
        for (index, text) in FunnelCopy.all.enumerated() {
            let location = "FunnelCopy[\(index)]"
            let padded = " \(text.lowercased()) "
            for token in StudyLint.bannedTokens where padded.contains(token) {
                XCTFail("\(location) carries banned token \"\(token.trimmingCharacters(in: .whitespaces))\": \(text)")
            }
            XCTAssertFalse(text.contains(ReviewLint.emDash),
                           "\(location) carries an em dash: \(text)")
            XCTAssertFalse(text.contains(" | "),
                           "\(location) carries a ' | ' separator: \(text)")
            XCTAssertFalse(text.contains("{"),
                           "\(location) leaks a slot: \(text)")
        }
    }

    /// Prices are NEVER hardcoded in the funnel (0082: `Product.price` only;
    /// an ASC price change must not orphan a string). The grep the brief
    /// demands, as a test.
    func testNoHardcodedPriceLiteralsInFunnelSources() throws {
        let dir = StudyTestData.repoURL("ImpulseMirror/Onboarding")
        let files = try FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for literal in ["$14", "$9", "14.99", "9.99"] {
                XCTAssertFalse(source.contains(literal),
                               "\(file.lastPathComponent) hardcodes \(literal)")
            }
        }
    }

    // MARK: - The demo quarantine (0082 finding 5)

    #if canImport(UIKit)
    /// A full demo pass leaves the store EMPTY: no Reach, no Target, no
    /// anything. Hosted for real — the demo surface is the live
    /// `QuickReflectionView`, and its zero-persistence rule lives in the
    /// view's own lifecycle, so only mounting it can prove the rule.
    func testTheDemoLeavesZeroRows() throws {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])

        // Transient, never inserted — exactly what the demo step mints.
        let transient = Target(displayName: "Instagram", urlScheme: "instagram://")
        var savedText: String?
        let demo = ReflectionDemo(
            prompt: "What sensation or thought brought you to Instagram right now?",
            stickerNote: FunnelCopy.demoSticker("Instagram"),
            onSave: { text, _ in savedText = text },
            onSkip: {})

        host(DemoReflectionView(target: transient, demo: demo)
            .modelContainer(container))

        let ctx = container.mainContext
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Reach>()), 0,
                       "the demo logged a reach")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 0,
                       "the transient target leaked into the store")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Study>()), 0)
        XCTAssertNil(savedText, "nothing was typed, so nothing should have been handed over")
    }

    /// The counter-proof that the harness can see a write at all: the SAME
    /// surface without demo mode logs its reach on appearance. If this ever
    /// stops writing, the zero-rows assertion above is proving nothing.
    func testTheRealSurfaceStillLogsItsReach() throws {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let ctx = container.mainContext
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        try ctx.save()

        host(QuickReflectionView(target: target, startedAt: Date(),
                                 surface: Surface.preview.rawValue) {}
            .modelContainer(container))

        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Reach>()), 1,
                       "the live surface must log the reach the moment it shows")
    }

    /// Mount a view in a real window and pump the run loop until its `.task`
    /// has had time to run.
    private func host(_ view: some View) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let controller = UIHostingController(rootView: view)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.7))
        window.isHidden = true
        window.rootViewController = nil
    }
    #endif
}

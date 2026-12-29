import XCTest
import SwiftData
#if canImport(UIKit)
import UIKit
#endif
@testable import ImpulseMirror

/// Mirrors a person names themself (0094): making one, keeping two of them
/// apart, and leaving the finished ones alone.
@MainActor
final class CustomMirrorTests: XCTestCase {

    // MARK: - Making one

    func testNamingAMirrorMakesAnOrdinaryRowWithNoAddress() throws {
        let ctx = try customMirrorStore()
        let gta = try named("  gta  6 ", in: ctx)

        XCTAssertEqual(gta.displayName, "gta 6")
        XCTAssertTrue(gta.isCustom)
        XCTAssertEqual(gta.urlScheme, "")
        XCTAssertNil(gta.bundleIdentifier)
        XCTAssertNil(gta.catalogKey)
        XCTAssertTrue(gta.isTracked)
        XCTAssertFalse(gta.canDeepLink)
        XCTAssertEqual(gta.mirrorStyle, .notification,
                       "a screen in the way would strand them in this app")
        XCTAssertEqual(gta.periods.filter { $0.end == nil }.count, 1,
                       "watching starts when the mirror does (0077)")
        #if canImport(UIKit)
        XCTAssertNotNil(UIImage(systemName: gta.sfSymbol))
        #endif

        let tv = try named("The TV", in: ctx)
        XCTAssertGreaterThan(tv.sortOrder, gta.sortOrder, "new ones go to the end of the list")
    }

    /// "Custom" means a name and nothing else. Each of these shares one of its
    /// marks and is something different.
    func testOnlyANamedMirrorIsCustom() {
        XCTAssertTrue(Target(displayName: "GTA", urlScheme: "").isCustom)
        XCTAssertFalse(Target(displayName: "Instagram", urlScheme: "instagram://",
                              catalogKey: "instagram").isCustom)
        XCTAssertFalse(Target(displayName: "Mail", urlScheme: "",
                              bundleIdentifier: "com.apple.mail").isCustom, "a Mac app")
        XCTAssertFalse(Target(displayName: "Mine", urlScheme: "mine://").isCustom,
                       "a custom app from before 0059 has an address")
        XCTAssertFalse(Target(displayName: "A", urlScheme: "", catalogKey: "a").isCustom,
                       "a catalog app that lost its address is still the catalog's")
    }

    func testTheSameNameIsTheSameMirror() throws {
        let ctx = try customMirrorStore()
        let first = try named("Café", in: ctx)
        guard case let .mirror(again, wasTracked) = MirrorCreation.track(named: " CAFE ", in: ctx)
        else { return XCTFail("expected the same mirror") }
        XCTAssertEqual(again.id, first.id)
        XCTAssertTrue(wasTracked)
        XCTAssertEqual(first.displayName, "Café", "the name they gave it stands")
        XCTAssertEqual(try rows(ctx).count, 1)
    }

    /// Naming a removed mirror brings it back: the same row, so its history and
    /// any automation come with it, in a new observation window. It asks the way a
    /// new one does, because that is what the page after naming says.
    func testNamingARemovedMirrorBringsItBack() throws {
        let ctx = try customMirrorStore()
        let first = try named("GTA", in: ctx)
        first.mirrorStyle = .screen
        ctx.insert(Reach(target: first, at: Date(), surface: Surface.byHand.rawValue,
                         intercepted: true, reflection: "bored"))
        first.isTracked = false
        first.endObserving()
        try ctx.save()

        guard case let .mirror(back, wasTracked) = MirrorCreation.track(named: "gta", in: ctx)
        else { return XCTFail("expected it back") }
        XCTAssertEqual(back.id, first.id)
        XCTAssertFalse(wasTracked, "it was not on the list a moment ago")
        XCTAssertTrue(back.isTracked)
        XCTAssertEqual(back.reaches.first?.reflection, "bored")
        XCTAssertEqual(back.mirrorStyle, .notification)
        XCTAssertEqual(back.periods.count, 2, "the time it was away stays on the record")
        XCTAssertEqual(try rows(ctx).count, 1)
    }

    /// An app from before 0059 can be opened, so its name leads down an app's route.
    /// That asks about the style, and until then the old one stands.
    func testNamingARemovedAppLeavesItsStyleAlone() throws {
        let ctx = try customMirrorStore()
        let old = Target(displayName: "Mine", urlScheme: "mine://", isTracked: false,
                         style: .count)
        ctx.insert(old)
        let back = try named("mine", in: ctx)
        XCTAssertEqual(back.id, old.id)
        XCTAssertTrue(back.isTracked)
        XCTAssertEqual(back.mirrorStyle, .count)
    }

    func testACatalogNameMakesNothingAndNamesTheApp() throws {
        let ctx = try customMirrorStore()
        guard case .app(let entry) = MirrorCreation.track(named: "Insta", in: ctx)
        else { return XCTFail("expected Instagram") }
        XCTAssertEqual(entry.key, "instagram")
        guard case .unusable = MirrorCreation.track(named: " \n ", in: ctx)
        else { return XCTFail("expected nothing") }
        XCTAssertTrue(try rows(ctx).isEmpty)
    }

    func testRenamingKeepsTheRowAndItsBinding() throws {
        let ctx = try customMirrorStore()
        let mirror = try named("GTA", in: ctx)
        _ = try named("The TV", in: ctx)
        let id = mirror.id, binding = TargetAppEntity(mirror).id

        XCTAssertTrue(MirrorCreation.rename(mirror, to: "  GTA  6 ", in: ctx))
        XCTAssertEqual(mirror.displayName, "GTA 6")
        XCTAssertEqual(mirror.id, id)
        XCTAssertEqual(TargetAppEntity(mirror).id, binding, "what the automation stored still fits")

        for refused in ["the tv", "Instagram", "  "] {
            XCTAssertFalse(MirrorCreation.rename(mirror, to: refused, in: ctx), refused)
        }
        XCTAssertEqual(mirror.displayName, "GTA 6")
    }

    /// The catalog's names are the catalog's: only a mirror with a typed name
    /// can be given another.
    func testACatalogMirrorCannotBeRenamed() throws {
        let ctx = try customMirrorStore()
        let instagram = MirrorCreation.track(try catalogEntry("Instagram"), in: ctx)
        XCTAssertFalse(MirrorCreation.rename(instagram, to: "The Gram", in: ctx))
        XCTAssertEqual(instagram.displayName, "Instagram")
    }

    // MARK: - Two of them are two

    /// Every mirror a person names stores the same empty address, and most of the
    /// code that tells apps apart does it by address. Each test below takes one
    /// of those places and puts two through it.

    /// A catalog entry with no address does not ship today
    /// (`testNothingShipsWithoutAScheme`), but the registry allows for one.
    private let addressless = SchemeRegistry.Entry(key: "test-addressless", name: "Addressless",
                                                   scheme: "", verifiedOn: "",
                                                   symbol: "app.dashed", category: .games)

    func testAddingACatalogAppNeverTakesOverANamedMirror() throws {
        let ctx = try customMirrorStore()
        let gta = try named("GTA", in: ctx), tv = try named("The TV", in: ctx)

        let added = MirrorCreation.track(addressless, in: ctx)
        XCTAssertNotEqual(added.id, gta.id)
        XCTAssertNotEqual(added.id, tv.id)
        XCTAssertEqual(try rows(ctx).count, 3)
        XCTAssertTrue(gta.isCustom && tv.isCustom, "neither was given the app's key")
        XCTAssertEqual([gta.displayName, tv.displayName], ["GTA", "The TV"])
    }

    func testBringingOneBackLeavesTheOtherAlone() throws {
        let ctx = try customMirrorStore()
        let gta = try named("GTA", in: ctx), tv = try named("The TV", in: ctx)
        gta.isTracked = false
        tv.isTracked = false

        MirrorCreation.retrack(tv, in: ctx)
        XCTAssertFalse(gta.isTracked)
        XCTAssertTrue(tv.isTracked)
        XCTAssertEqual(try rows(ctx).count, 2)
    }

    func testTheKeyReconcileGivesNeitherAKey() throws {
        let ctx = try customMirrorStore()
        let gta = try named("GTA", in: ctx), tv = try named("The TV", in: ctx)
        // One that shares a catalog app's name, which is the tempting mistake.
        let namesake = Target(displayName: "Instagram", urlScheme: "", sortOrder: 9,
                              style: .notification)
        ctx.insert(namesake)
        try ctx.save()

        for _ in 0..<2 { CatalogKeyBackfill.run(in: ctx, failureDetail: "test") }
        XCTAssertTrue([gta, tv, namesake].allSatisfy { $0.catalogKey == nil && $0.isCustom })
        XCTAssertEqual(try rows(ctx).count, 3)
    }

    func testBothHaveARowOnTheAddScreen() throws {
        let ctx = try customMirrorStore()
        let gta = try named("GTA", in: ctx), tv = try named("The TV", in: ctx)

        // With an address-less app in the catalog too: that is what puts the
        // empty string among the addresses already seen.
        for catalog in [SchemeRegistry.known, SchemeRegistry.known + [addressless]] {
            let built = TrackedAppsView.rows(for: [gta, tv], catalog: catalog)
            XCTAssertEqual(built.count, catalog.count + 2)
            XCTAssertEqual(Set(built.map(\.id)).count, built.count, "two rows share an id")
            let theirs = built.filter { $0.target != nil }
            XCTAssertEqual(theirs.map(\.name), ["GTA", "The TV"])
            XCTAssertEqual(theirs.compactMap(\.target?.id), [gta.id, tv.id])
            XCTAssertTrue(theirs.allSatisfy(\.isTracked))
        }
    }

    /// The name may be private, and removing the mirror is the only way to take it
    /// off that screen. An app we can open keeps its row there, on the list or not.
    func testARemovedOneIsNotOnTheAddScreen() throws {
        let ctx = try customMirrorStore()
        let secret = try named("Couples therapy", in: ctx), tv = try named("The TV", in: ctx)
        let old = Target(displayName: "Mine", urlScheme: "mine://")
        ctx.insert(old)
        for target in [secret, old] { target.isTracked = false }

        let shown = TrackedAppsView.rows(for: [secret, tv, old]).filter { $0.target != nil }
        XCTAssertEqual(shown.map(\.name), ["The TV", "Mine"])
        XCTAssertEqual(shown.map(\.isTracked), [true, false])
    }

    /// A mirror may take a removed one's name, and then the old one is not brought
    /// back beside it by any route: it has no row to tap, and its name leads to the
    /// mirror that has it now.
    func testOneNameIsNeverOnTheListTwice() throws {
        let ctx = try customMirrorStore()
        let old = try named("Novel", in: ctx), new = try named("GTA", in: ctx)
        old.isTracked = false
        XCTAssertTrue(MirrorCreation.rename(new, to: "Novel", in: ctx))

        XCTAssertEqual(TrackedAppsView.rows(for: try rows(ctx)).compactMap(\.target?.id), [new.id])
        guard case let .mirror(found, wasTracked) = MirrorCreation.track(named: "novel", in: ctx)
        else { return XCTFail("expected a mirror") }
        XCTAssertEqual(found.id, new.id)
        XCTAssertTrue(wasTracked)
        XCTAssertFalse(old.isTracked)
    }

    func testTheExportTellsTwoApartEvenWithOneName() throws {
        let ctx = try customMirrorStore()
        let old = try named("GTA", in: ctx)
        old.isTracked = false
        // Renaming may take a removed mirror's name, so two can share one.
        let new = try named("GTA 6", in: ctx)
        XCTAssertTrue(MirrorCreation.rename(new, to: "GTA", in: ctx))
        for (target, words) in [(old, "then"), (new, "now")] {
            ctx.insert(Reach(target: target, at: Date(), surface: Surface.byHand.rawValue,
                             intercepted: true, reflection: words))
        }
        try ctx.save()

        let reaches = try XCTUnwrap(try exported(ctx)["reaches"] as? [[String: Any]])
        let names = Dictionary(uniqueKeysWithValues: reaches.compactMap { row in
            (row["reflection"] as? String).map { ($0, row["app"] as? String) }
        })
        XCTAssertEqual(names, ["then": "GTA", "now": "GTA (2)"])
    }

    // MARK: - In Shortcuts

    /// What an automation stores in the action's App field, read back by a later
    /// launch from the file on disk. `suggestedEntities` is every tracked row
    /// through this same initializer, so a named mirror is offered like any other.
    func testShortcutsFindsTheRightMirrorAfterARelaunch() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("custom-mirror-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("store.sqlite")

        var bindings: [String: String] = [:]
        try autoreleasepool {
            let ctx = try customMirrorStore(at: url)
            for name in ["GTA", "The TV", "🎮"] {
                let entity = TargetAppEntity(try named(name, in: ctx))
                XCTAssertEqual(entity.displayName, name)
                bindings[entity.id] = name
            }
        }
        XCTAssertEqual(bindings.count, 3, "two mirrors were offered under one id")

        let ctx = try customMirrorStore(at: url)
        CatalogKeyBackfill.run(in: ctx, failureDetail: "test")   // as every launch does
        let rows = try rows(ctx)
        for (binding, name) in bindings {
            XCTAssertEqual(TargetStore.shared.target(entityId: binding, among: rows)?.displayName, name)
        }
    }

    // MARK: - Nothing to set up

    /// A mirror nobody connected is finished. Every glyph, guide and banner about
    /// setting one up reads this one answer.
    func testANamedMirrorIsNeverWaitingToBeSetUp() {
        let mine = Target(displayName: "GTA", urlScheme: "", style: .notification)
        let instagram = Target(displayName: "Instagram", urlScheme: "instagram://",
                               catalogKey: "instagram")
        defer { [mine, instagram].forEach { Target.pruneResidue(for: $0.id) } }

        XCTAssertFalse(AutomationVerification.setupPending(for: mine))
        XCTAssertTrue(AutomationVerification.setupPending(for: instagram))
        XCTAssertTrue(AutomationVerification.isByHandOnly(mine))
        XCTAssertFalse(AutomationVerification.isByHandOnly(instagram))

        for target in [mine, instagram] { AutomationVerification.recordFired(targetId: target.id) }
        XCTAssertFalse(AutomationVerification.setupPending(for: mine))
        XCTAssertFalse(AutomationVerification.setupPending(for: instagram))
        XCTAssertFalse(AutomationVerification.isByHandOnly(mine), "it asks by itself now")
    }

    /// The rule holds because every screen asks about the mirror. The older
    /// question, by id alone, would nag again wherever it crept back in.
    func testNoScreenAsksTheOlderQuestion() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ImpulseMirror")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources,
                                                                 includingPropertiesForKeys: nil))
        var asking: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let name = file.lastPathComponent
            guard name != "AutomationVerification.swift",
                  try String(contentsOf: file, encoding: .utf8).contains("setupPending(targetId:")
            else { continue }
            asking.append(name)
        }
        XCTAssertEqual(asking, [], "these decide a mirror needs setting up without looking at it")
    }

    private func rows(_ ctx: ModelContext) throws -> [Target] {
        try ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))
    }
}

/// "I'm reaching for it" (0094): a reach started inside the app.
@MainActor
final class ByHandReachTests: XCTestCase {

    private let id = UUID()

    override func setUp() async throws {
        ReflectionRouter.shared.clear()
        RetriggerGuard.stamp(id, at: .distantPast)
    }

    override func tearDown() async throws {
        ReflectionRouter.shared.clear()
        RetriggerGuard.forget(id)
        RetriggerGuard.stampAny(at: .distantPast)
    }

    func testItCounts() {
        XCTAssertFalse(MirrorStats.uncounted.contains(Surface.byHand.rawValue))
    }

    /// Two surfaces start in the app. For everything else the screens underneath
    /// stand down, and a new surface has to say which it is.
    func testOnlyWritingAndReachingStartInTheApp() {
        XCTAssertEqual(Set(Surface.allCases.filter(\.startsInApp)), [.manual, .byHand])
        for (surface, startsHere) in [("byHand", true), ("manual", true), ("appIntent", false),
                                      ("a newer build's", false)] {
            XCTAssertEqual(PendingReflection(kind: .app(id), startedAt: Date(),
                                             surface: surface).startsInApp, startsHere, surface)
        }
    }

    /// The router waits for whatever stands over the home to leave before it puts
    /// a question up, and in the test host that can be the last test's cover.
    private func question() async throws -> PendingReflection {
        for _ in 0..<100 {
            if let pending = ReflectionRouter.shared.pending { return pending }
            try await Task.sleep(for: .milliseconds(50))
        }
        return try XCTUnwrap(ReflectionRouter.shared.pending, "the question never came up")
    }

    /// Opening the connected app seconds later is the same reach: the automation
    /// runs, finds the window armed, and records nothing.
    func testTheAppItselfOpeningNextIsNotASecondReach() async throws {
        XCTAssertTrue(RetriggerGuard.shouldReflect(id))
        ByHandReach.begin(targetId: id)
        XCTAssertFalse(RetriggerGuard.shouldReflect(id), "at the tap, not when the screen shows")

        let asked = try await question()
        XCTAssertEqual(asked.kind, .app(id))
        XCTAssertEqual(asked.surface, Surface.byHand.rawValue)
        XCTAssertFalse(RetriggerGuard.shouldReflect(id))
        for style in MirrorStyle.allCases {
            XCTAssertEqual(InterceptionGate.decide(targetId: id, style: style,
                                                   notificationsAllowed: true),
                           .silent(.cooldown), style.label)
        }
        XCTAssertTrue(RetriggerGuard.shouldReflect(UUID()), "only this mirror")
    }

    /// They thought about it for a minute, then walked out to the app without
    /// pressing anything. The window from the tap has run out by then.
    func testLeavingWithTheQuestionUpArmsTheWindowAgain() async throws {
        ByHandReach.begin(targetId: id)
        _ = try await question()
        RetriggerGuard.stamp(id, at: .distantPast)
        ByHandReach.leftTheApp()
        XCTAssertFalse(RetriggerGuard.shouldReflect(id))
    }

    /// Only a reach started by hand. An automation's own reflection has its own
    /// rules, and with nothing up there is nothing to arm.
    func testLeavingAnythingElseArmsNothing() async throws {
        ByHandReach.leftTheApp()
        XCTAssertTrue(RetriggerGuard.shouldReflect(id))

        for surface in Surface.allCases where surface != .byHand {
            ReflectionRouter.shared.begin(targetId: id, surface: surface.rawValue)
            let asked = try await question()
            XCTAssertEqual(asked.surface, surface.rawValue)
            RetriggerGuard.stamp(id, at: .distantPast)
            ByHandReach.leftTheApp()
            XCTAssertTrue(RetriggerGuard.shouldReflect(id), surface.rawValue)
            ReflectionRouter.shared.clear()
        }
    }

    // MARK: - One reach, however often it starts

    /// Tap, and put the answer where the question would: on the row it was handed,
    /// or on a new one (`QuickReflectionView.logInterception`). No words is the
    /// question closed again.
    @discardableResult
    private func tap(_ mirror: Target, at now: Date, answering words: String? = nil,
                     in ctx: ModelContext) async throws -> Reach {
        ByHandReach.begin(targetId: mirror.id, now: now, in: ctx)
        let asked = try await question()
        XCTAssertEqual(asked.startedAt, now)
        ReflectionRouter.shared.clear()

        let row: Reach
        if let id = asked.reachId {
            row = try XCTUnwrap(mirror.reaches.first { $0.id == id }, "handed a row that is not there")
        } else {
            row = Reach(target: mirror, at: now, surface: asked.surface, intercepted: true)
            ctx.insert(row)
        }
        row.reflection = words
        try ctx.save()
        return row
    }

    private func counted(_ mirror: Target) -> Int { MirrorStats.reaches(mirror.reaches).count }

    func testTappingAgainWithinTheWindowIsTheSameReach() async throws {
        let ctx = try customMirrorStore()
        let gta = try named("GTA", in: ctx)
        defer { RetriggerGuard.forget(gta.id) }
        let start = Date()

        let first = try await tap(gta, at: start, in: ctx)
        let again = try await tap(gta, at: start.addingTimeInterval(4), answering: "bored", in: ctx)
        XCTAssertEqual(again.id, first.id)
        XCTAssertEqual(counted(gta), 1)

        // Every tap arms the window for itself, so this one is past the second.
        let later = start.addingTimeInterval(4 + RetriggerGuard.window)
        let next = try await tap(gta, at: later, in: ctx)
        XCTAssertNotEqual(next.id, first.id)
        XCTAssertEqual(counted(gta), 2)
    }

    /// The connected app opened, its automation counted that and armed the window,
    /// and they came here to say why. Minimal may have asked. Silent never does.
    func testTappingAfterTheAutomationCountedIsTheSameReach() async throws {
        let ctx = try customMirrorStore()
        let now = Date()
        for asked in [true, false] {
            let mirror = try named(asked ? "Minimal" : "Silent", in: ctx)
            defer { RetriggerGuard.forget(mirror.id) }
            let open = Reach(target: mirror, at: now, intercepted: asked)
            ctx.insert(open)
            RetriggerGuard.stamp(mirror.id, at: now)

            let answered = try await tap(mirror, at: now.addingTimeInterval(3), in: ctx)
            XCTAssertEqual(answered.id, open.id, mirror.displayName)
            XCTAssertEqual(counted(mirror), 1, mirror.displayName)
            XCTAssertTrue(open.intercepted, "it has been asked about now")
        }
    }

    /// The question opens empty and saves what is in its field, so a reach that has
    /// its words is not asked about on the same row again.
    func testTappingAgainKeepsTheWordsAlreadyGiven() async throws {
        let ctx = try customMirrorStore()
        let gta = try named("GTA", in: ctx)
        defer { RetriggerGuard.forget(gta.id) }
        let start = Date()

        let first = try await tap(gta, at: start, answering: "bored", in: ctx)
        for (n, words) in [nil, "tired too", nil].enumerated() {
            try await tap(gta, at: start.addingTimeInterval(Double(n + 1) * 5),
                          answering: words, in: ctx)
        }
        XCTAssertEqual(first.reflection, "bored")
        XCTAssertEqual(Set(gta.reaches.compactMap(\.reflection)), ["bored", "tired too"])
        XCTAssertEqual(counted(gta), 1)
        XCTAssertTrue(gta.reaches.allSatisfy { $0.at == start }, "all of it is one moment")
    }

    /// They thought about it for three minutes, closed it, and tapped again.
    func testAQuestionThatStayedUpIsStillTheSameReach() async throws {
        let ctx = try customMirrorStore()
        let gta = try named("GTA", in: ctx)
        defer { RetriggerGuard.forget(gta.id) }
        let start = Date()

        let first = try await tap(gta, at: start, in: ctx)
        RetriggerGuard.stamp(gta.id, at: start.addingTimeInterval(180))
        let again = try await tap(gta, at: start.addingTimeInterval(185), in: ctx)
        XCTAssertEqual(again.id, first.id)
    }

    /// An armed window is not proof of a reach: the question may never have come
    /// up. A tap then is a reach of its own, also on a mirror with a note from
    /// just now or a reach from an hour ago.
    func testAnArmedWindowAloneIsNotAReach() async throws {
        let ctx = try customMirrorStore()
        let now = Date()
        for (name, before) in [("Only writing", [(-5.0, Surface.manual)]),
                               ("Long ago", [(-3_600.0, .byHand)]),
                               ("Nothing", [])] {
            let mirror = try named(name, in: ctx)
            defer { RetriggerGuard.forget(mirror.id) }
            for (seconds, surface) in before {
                ctx.insert(Reach(target: mirror, at: now.addingTimeInterval(seconds),
                                 surface: surface.rawValue, intercepted: true))
            }
            RetriggerGuard.stamp(mirror.id, at: now.addingTimeInterval(-2))

            let earlier = counted(mirror)
            try await tap(mirror, at: now, in: ctx)
            XCTAssertEqual(counted(mirror), earlier + 1, name)
        }
    }

    /// The export says what it was in plain words, counts it, and its grid still
    /// adds up to its log (0093's invariant) with two named mirrors in it.
    func testTheExportCountsItAndTheGridStillAddsUp() throws {
        let ctx = try customMirrorStore()
        let day = Date(timeIntervalSince1970: 1_772_000_000)
        for (i, name) in ["GTA", "The TV"].enumerated() {
            let mirror = try named(name, in: ctx)
            mirror.periods.forEach { $0.start = day.addingTimeInterval(-86_400) }
            for n in 0...i {
                ctx.insert(Reach(target: mirror, at: day.addingTimeInterval(Double(n) * 600),
                                 surface: Surface.byHand.rawValue, intercepted: true))
            }
            ctx.insert(Reach(target: mirror, at: day, surface: Surface.manual.rawValue,
                             intercepted: true, reflection: "just writing"))
        }
        try ctx.save()

        let file = try exported(ctx, now: day.addingTimeInterval(86_400))
        let log = try XCTUnwrap(file["reaches"] as? [[String: Any]])
        let days = try XCTUnwrap(file["days"] as? [[String: Any]])

        XCTAssertEqual(log.map { $0["recorded"] as? String }, ["by hand", "by hand", "by hand"])
        XCTAssertEqual((file["otherNotes"] as? [Any])?.count, 2, "the two journal entries are not reaches")

        // Per mirror, because two that were taken for one would still sum.
        for (name, count) in [("GTA", 1), ("The TV", 2)] {
            XCTAssertEqual(log.filter { $0["app"] as? String == name }.count, count, name)
            let cells = days.filter { $0["app"] as? String == name }
            XCTAssertEqual(cells.reduce(0) { $0 + (($1["reaches"] as? Int) ?? 0) }, count, name)
        }
    }
}

/// A name somebody typed for themself stays on the phone (0094). `MirrorName`
/// says so; this is the version that fails a build.
@MainActor
final class CustomMirrorPrivacyTests: XCTestCase {

    private let secret = "Couples therapy homework"

    /// The usage counts are a closed list of fixed words with nowhere to put a
    /// name, and adding a mirror sends the one it always has.
    func testUsageCountsHaveNoRoomForAName() {
        XCTAssertEqual(AnalyticsEvent.firstTargetAdded.rawValue, "target.first_added")
        for event in AnalyticsEvent.allCases {
            XCTAssertEqual(AnalyticsEvent(rawValue: event.rawValue), event)
        }
    }

    /// The failure ledger's app column is filled in one place, after an app would
    /// not open. We never try to open one of these, and its name is no code.
    func testAFailureCannotCarryTheName() throws {
        let ctx = try customMirrorStore()
        let mirror = try named(secret, in: ctx)
        XCTAssertFalse(mirror.canDeepLink)
        XCTAssertEqual(AppCode(displayName: mirror.displayName), .other)
    }

    /// The parked research tally. A mirror counts as "other" whatever it is
    /// called, even when the catalog later learns an app of that name: its
    /// person never told us they use that app.
    func testTheResearchTallyNeverLearnsTheName() throws {
        let ctx = try customMirrorStore()
        let mirror = try named(secret, in: ctx)
        let namesakes = ["Instagram", "Tinder"].map {
            Target(displayName: $0, urlScheme: "", style: .notification)
        }
        namesakes.forEach(ctx.insert)
        let reaches = ([mirror] + namesakes).map {
            Reach(target: $0, at: Date(), surface: Surface.byHand.rawValue,
                  intercepted: true, reflection: "\(secret) again")
        }
        reaches.forEach(ctx.insert)
        try ctx.save()

        let payload = try XCTUnwrap(ResearchPayload.build(from: reaches, week: "2026-W30"))
        XCTAssertEqual(payload.cells.reduce(0) { $0 + $1.reaches }, 3)
        XCTAssertTrue(payload.cells.allSatisfy { $0.app == .other && $0.category == .other })
        let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self).lowercased()
        for word in ["couples", "therapy", "instagram", "tinder", "dating"] {
            XCTAssertFalse(json.contains(word), "leaked \(word)")
        }
    }

    /// The weekly review goes to a writer over the network and names every app it
    /// talks about. These are left out of it, words and all.
    func testTheWeeklyReviewNeverHearsOfIt() throws {
        let ctx = try customMirrorStore()
        let now = Date()
        let mirror = try named(secret, in: ctx)
        let instagram = Target(displayName: "Instagram", urlScheme: "instagram://",
                               catalogKey: "instagram", sortOrder: 1)
        ctx.insert(instagram)
        for i in 0..<12 {
            for target in [mirror, instagram] {
                ctx.insert(Reach(target: target, at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                                 surface: Surface.byHand.rawValue, intercepted: true,
                                 reflection: "a reason for \(target.displayName)"))
            }
        }
        // Watching has to have begun before the reaches did.
        for target in [mirror, instagram] {
            target.beginObserving(in: ctx)
            target.periods.forEach { $0.start = now.addingTimeInterval(-30 * 86_400) }
        }
        try ctx.save()

        let digest = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        let json = String(decoding: try JSONEncoder().encode(digest), as: UTF8.self)
        XCTAssertTrue(json.contains("a reason for Instagram"), "the control: other apps are in it")
        XCTAssertFalse(json.contains(secret))
        XCTAssertEqual(digest.reachLog?.count, 12)
    }
}

/// The words around these mirrors, held to the house rules.
@MainActor
final class CustomMirrorCopyTests: XCTestCase {

    private func everyLine(for name: String) -> [String] {
        let mine = Target(displayName: name, urlScheme: "")
        let instagram = SchemeRegistry.known[0]
        let added = Target(displayName: instagram.name, urlScheme: instagram.scheme,
                           catalogKey: instagram.key)
        let meanings: [MirrorName.Meaning] = [.unusable, .new(name), .tracked(mine), .removed(mine),
                                              .app(instagram)]
        return [CustomMirrorCopy.addRow, CustomMirrorCopy.addRowDetail,
                CustomMirrorCopy.searchNote, CustomMirrorCopy.searchChip(name),
                CustomMirrorCopy.onYourList,
                CustomMirrorCopy.namingTitle, CustomMirrorCopy.namingNote,
                CustomMirrorCopy.namingAction, CustomMirrorCopy.renamingTitle,
                CustomMirrorCopy.renamingAction, CustomMirrorCopy.alreadyThere,
                CustomMirrorCopy.hint(for: .mirror(name)), CustomMirrorCopy.hint(for: .app(name)),
                CustomMirrorCopy.added(name),
                CustomMirrorCopy.byHandTitle, CustomMirrorCopy.byHandNote(name),
                CustomMirrorCopy.connectTitle, CustomMirrorCopy.connectAction,
                CustomMirrorCopy.inTrigger, CustomMirrorCopy.appInTrigger,
                CustomMirrorCopy.inAction, CustomMirrorCopy.wrongApp(name),
                CustomMirrorCopy.testAction, CustomMirrorCopy.testWaiting(name),
                CustomMirrorCopy.reachAction, CustomMirrorCopy.reachMenuItem(name),
                CustomMirrorCopy.nameRow, CustomMirrorCopy.removeHint(name),
                CustomMirrorCopy.removalUndo, CustomMirrorCopy.journalEmpty(name),
                CustomMirrorCopy.noStylesYet]
            + MirrorStyle.allCases.flatMap {
                [CustomMirrorCopy.connectNote(name, style: $0),
                 CustomMirrorCopy.connectRowNote(name, style: $0),
                 CustomMirrorCopy.testNote(name, style: $0),
                 CustomMirrorCopy.diagramEnd(name, style: $0),
                 $0.blurb(app: name, opensApp: false)]
            }
            + [[], [added]].flatMap { rows in
                meanings.compactMap { CustomMirrorCopy.hint(for: $0, among: rows) }
            }
    }

    func testEveryLineFollowsTheHouseRules() {
        for line in everyLine(for: "GTA") {
            XCTAssertFalse(line.contains(ReviewLint.emDash), "em dash in: \(line)")
            XCTAssertFalse(line.contains("1 times"), line)
            XCTAssertFalse(line.contains("  "), "a double space from a bad join: \(line)")
            XCTAssertEqual(line, line.trimmingCharacters(in: .whitespacesAndNewlines))
            for phrase in ReviewLint.bannedPhrases {
                XCTAssertFalse(line.lowercased().contains(phrase), "\"\(phrase)\" in: \(line)")
            }
        }
    }

    /// The one fact nobody may be left to find out for themselves, said before
    /// they connect anything and again where they could choose the full screen.
    func testTheCatchIsToldUpFront() {
        XCTAssertTrue(CustomMirrorCopy.connectNote("GTA", style: .notification)
            .contains("We can't send you back to GTA"))
        let standard = MirrorStyle.screen.blurb(app: "GTA", opensApp: false)
        XCTAssertTrue(standard.contains("We can't send you on to GTA"))
        XCTAssertTrue(standard.contains("go back to it yourself"))
    }

    /// Minimal and Silent leave the app open where it is, so for them nothing is
    /// different and nothing is said.
    func testOnlyStandardReadsDifferently() {
        for style in MirrorStyle.allCases {
            XCTAssertEqual(style.blurb(app: "GTA", opensApp: false) == style.blurb(app: "GTA"),
                           style != .screen, style.label)
        }
    }

    /// The page after naming, the mirror's own page and the guide's drawing all say
    /// what will happen when the app is opened, and the style decides that. Only
    /// Standard leaves them somewhere to come back from.
    func testWhatAnOpenDoesIsSaidForTheStyleItHas() {
        for style in MirrorStyle.allCases {
            let note = CustomMirrorCopy.connectNote("GTA", style: style)
            XCTAssertEqual(note.contains("notification"), style == .notification, style.label)
            XCTAssertEqual(note.contains("We can't send you"), style != .count, style.label)
            XCTAssertEqual(CustomMirrorCopy.diagramEnd("GTA", style: style),
                           style == .screen ? "you go back to GTA" : "GTA opens", style.label)
            let row = CustomMirrorCopy.connectRowNote("GTA", style: style)
            XCTAssertEqual(row.contains("asks"), style != .count, style.label)
        }
    }

    /// A name for a page has to hold for a game, a book and the TV, so the button
    /// names the act and not the thing.
    func testTheButtonDoesNotAssumeAnApp() {
        for line in [CustomMirrorCopy.reachAction, CustomMirrorCopy.byHandTitle,
                     CustomMirrorCopy.byHandNote("a book")] {
            XCTAssertFalse(line.lowercased().contains("app"), line)
        }
    }
}

// MARK: - Shared

@MainActor
private func customMirrorStore(at url: URL? = nil) throws -> ModelContext {
    let schema = Schema(versionedSchema: SchemaV6.self)
    let config = url.map { ModelConfiguration(schema: schema, url: $0) }
        ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    return ModelContext(try ModelContainer(for: schema, configurations: [config]))
}

/// Thrown, not skipped: a name that stops making a mirror has to fail the test
/// that needed one.
private struct NotAMirror: Error { let name: String }

@MainActor
private func named(_ name: String, in ctx: ModelContext) throws -> Target {
    guard case .mirror(let target, _) = MirrorCreation.track(named: name, in: ctx) else {
        throw NotAMirror(name: name)
    }
    return target
}

@MainActor
private func catalogEntry(_ name: String) throws -> SchemeRegistry.Entry {
    try XCTUnwrap(SchemeRegistry.known.first { $0.name == name })
}

/// The export as a reader meets it: the file, parsed.
@MainActor
private func exported(_ ctx: ModelContext, now: Date = Date()) throws -> [String: Any] {
    let url = try XCTUnwrap(ReflectionsExport.write(ctx: ctx, now: now, timeZone: .gmt)).url
    defer { ReflectionsExport.cleanup() }
    return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

import XCTest
import SwiftData
@testable import AttentionMirror

/// The journal's scoping rule (0065): a mirror is the only door to the journal,
/// and it shows that app's entries and no one else's.
///
/// Worth its own suite because the scoped predicate walks an **optional
/// relationship** (`$0.target?.id == targetId`), which is the shape SwiftData has
/// historically translated badly — and because a reach with no `target` at all (an
/// old web one, kept by the 0065 park) has to fall quietly out of a scoped list
/// rather than throw or leak into another app's journal.
final class JournalScopeTests: XCTestCase {

    @MainActor
    private func makeContext() -> ModelContext {
        // The explicit Schema + ModelConfiguration(schema:) pattern, same as every
        // other test suite.
        let schema = Schema([Reach.self, Target.self, WebTarget.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    /// A store with two apps, a web reach, and a wordless reach — the mix the
    /// launch build actually carries.
    @MainActor
    private func seed(_ ctx: ModelContext) -> (instagram: Target, youtube: Target) {
        let instagram = Target(displayName: "Instagram", urlScheme: "instagram://")
        let youtube = Target(displayName: "YouTube", urlScheme: "youtube://")
        let reddit = WebTarget(host: "reddit.com", displayName: "Reddit")
        ctx.insert(instagram)
        ctx.insert(youtube)
        ctx.insert(reddit)

        let now = Date()
        // Instagram: two with words, one without.
        ctx.insert(Reach(target: instagram, at: now.addingTimeInterval(-100),
                         intercepted: true, reflection: "bored in the queue"))
        ctx.insert(Reach(target: instagram, at: now.addingTimeInterval(-50),
                         intercepted: true, reflection: "checking one thing"))
        ctx.insert(Reach(target: instagram, at: now.addingTimeInterval(-25),
                         intercepted: true, reflection: nil))
        // YouTube: one with words.
        ctx.insert(Reach(target: youtube, at: now.addingTimeInterval(-75),
                         intercepted: true, reflection: "wanted the recipe"))
        // A parked-era web reach: words, but no `target` at all.
        ctx.insert(Reach(webTarget: reddit, at: now.addingTimeInterval(-60),
                         surface: Surface.safariExt.rawValue,
                         intercepted: true, reflection: "just scrolling"))
        return (instagram, youtube)
    }

    // MARK: - Scoped to one mirror

    @MainActor
    func testScopedToATargetReturnsOnlyThatAppsWords() throws {
        let ctx = makeContext()
        let (instagram, _) = seed(ctx)

        let entries = try ctx.fetch(JournalsListView.entriesDescriptor(target: instagram))

        XCTAssertEqual(entries.count, 2, "only Instagram's two reaches that carry words")
        XCTAssertEqual(Set(entries.compactMap(\.reflection)),
                       ["bored in the queue", "checking one thing"])
        XCTAssertTrue(entries.allSatisfy { $0.target?.id == instagram.id },
                      "no other app's words may appear in a mirror's journal")
    }

    @MainActor
    func testTheOtherMirrorSeesOnlyItsOwn() throws {
        let ctx = makeContext()
        let (_, youtube) = seed(ctx)

        let entries = try ctx.fetch(JournalsListView.entriesDescriptor(target: youtube))

        XCTAssertEqual(entries.map(\.reflection), ["wanted the recipe"])
    }

    /// The 0065 consequence, asserted rather than assumed: words on a web reach
    /// have no mirror to be shown in, so no scoped list may surface them. They stay
    /// in the store (the park keeps the data), they are just unreachable in UI.
    @MainActor
    func testAWebReachNeverLeaksIntoAnAppsJournal() throws {
        let ctx = makeContext()
        let (instagram, youtube) = seed(ctx)

        for target in [instagram, youtube] {
            let entries = try ctx.fetch(JournalsListView.entriesDescriptor(target: target))
            XCTAssertFalse(entries.contains { $0.reflection == "just scrolling" },
                           "a reach with no target must fall out of every scoped list")
            XCTAssertTrue(entries.allSatisfy { $0.webTarget == nil })
        }
    }

    @MainActor
    func testScopedEntriesAreNewestFirst() throws {
        let ctx = makeContext()
        let (instagram, _) = seed(ctx)

        let entries = try ctx.fetch(JournalsListView.entriesDescriptor(target: instagram))

        XCTAssertEqual(entries.map(\.reflection),
                       ["checking one thing", "bored in the queue"],
                       "newest first, same as the unscoped list always was")
    }

    /// The journal and the mirror's quote card must agree on what counts as an
    /// entry, on both branches of the descriptor.
    ///
    /// Asserted against `MirrorView`'s actual rule rather than described in a
    /// comment: the card filters `!($0.reflection ?? "").isEmpty`, so if the
    /// descriptor ever diverges, one screen offers a door to entries the other
    /// says do not exist. Whitespace-only is included by both, deliberately —
    /// the user typed something, even if it was a space.
    @MainActor
    func testEntryRuleAgreesWithTheMirrorsQuoteCard() throws {
        let ctx = makeContext()
        let (instagram, _) = seed(ctx)
        ctx.insert(Reach(target: instagram, at: Date(), intercepted: true, reflection: ""))
        ctx.insert(Reach(target: instagram, at: Date(), intercepted: true, reflection: "   "))

        // MirrorView.recentWords' rule, applied to every reach in the store.
        let allReaches = try ctx.fetch(FetchDescriptor<Reach>())
        let mirrorRule = Set(allReaches
            .filter { !($0.reflection ?? "").isEmpty && $0.target?.id == instagram.id }
            .map(\.id))

        let scoped = Set(try ctx.fetch(
            JournalsListView.entriesDescriptor(target: instagram)).map(\.id))
        XCTAssertEqual(scoped, mirrorRule,
                       "scoped journal and quote card must select the same reaches")

        // The unscoped branch took the same change and needs the same guarantee.
        let unscopedRule = Set(allReaches
            .filter { !($0.reflection ?? "").isEmpty }.map(\.id))
        let unscoped = Set(try ctx.fetch(
            JournalsListView.entriesDescriptor(target: nil)).map(\.id))
        XCTAssertEqual(unscoped, unscopedRule)
        XCTAssertTrue(unscoped.count > scoped.count, "the web reach is only in the unscoped set")
    }

    @MainActor
    func testATargetWithNoWordsGetsAnEmptyList() throws {
        let ctx = makeContext()
        let lonely = Target(displayName: "Slack", urlScheme: "slack://")
        ctx.insert(lonely)
        _ = seed(ctx)

        let entries = try ctx.fetch(JournalsListView.entriesDescriptor(target: lonely))

        XCTAssertTrue(entries.isEmpty)
    }

    // MARK: - Unscoped (kept for a possible future global entry point)

    /// Nothing in a shipping build passes nil any more, but the mode still has to
    /// work — it is the fallback a future global journal would use.
    @MainActor
    func testUnscopedStillReturnsEveryWordIncludingWebOnes() throws {
        let ctx = makeContext()
        _ = seed(ctx)

        let entries = try ctx.fetch(JournalsListView.entriesDescriptor(target: nil))

        XCTAssertEqual(entries.count, 4, "three app reaches with words, plus the web one")
        XCTAssertTrue(entries.contains { $0.reflection == "just scrolling" })
        XCTAssertFalse(entries.contains { $0.reflection == nil },
                       "a wordless reach is not a journal entry")
    }
}

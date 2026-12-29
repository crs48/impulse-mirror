import XCTest
@testable import ImpulseMirror

/// Where a catalog tap lands (2026-09-08): the style step, the guide, or the
/// manage sheet.
///
/// The rule is small and its two flags are easy to set independently, which is
/// exactly why it is a value with tests rather than three branches inside
/// `TrackedAppsView.open`. What these pin is that `asksStyle` and
/// `showsUntrack` stay opposites: making a mirror asks the style and offers no
/// removal, returning to one does the reverse.
@MainActor
final class AddMirrorRouteTests: XCTestCase {

    // MARK: - Making a mirror

    /// The tap that creates a row from the catalog. Its own constant rather
    /// than a derivation — see the note on `existing` about macOS, where
    /// `setupPending` is always false and a derived route would greet a
    /// brand-new mirror with "this mirror is working".
    func testCreatingAMirrorAsksTheStyleAndOffersNoRemoval() {
        XCTAssertEqual(AddMirrorRoute.creating,
                       .setup(asksStyle: true, showsUntrack: false))
    }

    /// Untracking is soft (0016), so a removed mirror comes back as a row with
    /// a `Target` still on it. Reviving it is making a mirror, not returning
    /// to one: it goes through the style step, and gets no remove row for a
    /// mirror the user has this second chosen to have again.
    func testRevivingAnUntrackedRowIsACreation() {
        XCTAssertEqual(AddMirrorRoute.existing(wasTracked: false, setupPending: true),
                       AddMirrorRoute.creating)
    }

    /// `Target.pruneResidue` forgets the firing record at untrack, so a mirror
    /// that once worked is `setupPending` again when it comes back. This is
    /// what keeps the revival on the creating path instead of dropping it on
    /// the manage sheet with its style never asked.
    func testARevivedMirrorIsPendingBecauseUntrackForgetsItsFiring() {
        let id = UUID()
        defer { Target.pruneResidue(for: id) }
        AutomationVerification.recordFired(targetId: id)
        XCTAssertFalse(AutomationVerification.setupPending(targetId: id),
                       "a fired automation is not pending")
        Target.pruneResidue(for: id)
        XCTAssertTrue(AutomationVerification.setupPending(targetId: id),
                      "untracking must return the mirror to the setup path, "
                      + "or a revived mirror never gets asked its style")
    }

    // MARK: - Returning to one

    /// Coming back to finish a half-built automation. Asking the style again
    /// here would be the screen forgetting an answer the user gave on the way
    /// in; the remove row is offered because this mirror existed before the
    /// tap and there is something to remove.
    func testResumingATrackedMirrorSkipsTheStyleAndOffersRemoval() {
        XCTAssertEqual(AddMirrorRoute.existing(wasTracked: true, setupPending: true),
                       .setup(asksStyle: false, showsUntrack: true))
    }

    /// A mirror whose automation has fired needs no instructions (0078).
    /// Neither flag applies: the manage sheet carries its own removal.
    func testAConnectedMirrorGoesToTheManageSheet() {
        XCTAssertEqual(AddMirrorRoute.existing(wasTracked: true, setupPending: false),
                       .manage)
        XCTAssertEqual(AddMirrorRoute.existing(wasTracked: false, setupPending: false),
                       .manage)
    }

    // MARK: - A mirror the person named themself (0094)

    /// Nothing starts it but a tap, so there is no automation to finish and none
    /// to vouch for: neither the guide nor the manage sheet has anything to say.
    /// Removal follows the same rule as everywhere else.
    func testANamedMirrorGetsItsOwnShortScreen() {
        XCTAssertEqual(AddMirrorRoute.existing(wasTracked: true, setupPending: false,
                                               byHandOnly: true),
                       .named(showsUntrack: true))
        XCTAssertEqual(AddMirrorRoute.existing(wasTracked: false, setupPending: false,
                                               byHandOnly: true),
                       .named(showsUntrack: false))
    }

    /// Read off the row itself: once an automation has fired for one, it is a
    /// connected mirror like any other and gets the manage sheet.
    func testAConnectedNamedMirrorIsManagedLikeAnyOther() {
        let mine = Target(displayName: "GTA", urlScheme: "", style: .notification)
        defer { Target.pruneResidue(for: mine.id) }
        XCTAssertEqual(AddMirrorRoute.existing(mine, wasTracked: true),
                       .named(showsUntrack: true))
        AutomationVerification.recordFired(targetId: mine.id)
        XCTAssertEqual(AddMirrorRoute.existing(mine, wasTracked: true), .manage)
    }

    // MARK: - The invariant

    /// The pair that would drift. A mirror you are making has no history to
    /// remove; one you are returning to has already answered the style. No
    /// input may produce both, or neither on a setup route.
    func testAsksStyleAndShowsUntrackAreAlwaysOpposites() {
        var routes: [AddMirrorRoute] = [.creating]
        for wasTracked in [true, false] {
            for pending in [true, false] {
                routes.append(.existing(wasTracked: wasTracked, setupPending: pending))
            }
        }
        for route in routes {
            guard case let .setup(asksStyle, showsUntrack) = route else { continue }
            XCTAssertNotEqual(asksStyle, showsUntrack,
                              "\(route) offers removal on a mirror being made, "
                              + "or re-asks the style on one being resumed")
        }
    }
}

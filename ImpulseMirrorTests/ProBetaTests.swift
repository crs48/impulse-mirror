import XCTest
@testable import ImpulseMirror

/// The Pro beta gate (0075). Everything here drives `ProBeta` through its
/// injectable seams — a scratch `UserDefaults`, an explicit hash, an explicit
/// clock — so no test touches Info.plist or real time.
@MainActor
final class ProBetaTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    /// SHA256("com.impulsemirror.probeta.v1" + "sesame") — computed by the
    /// exact one-liner documented next to `PRO_BETA_CODE_HASH` in
    /// `Signing.xcconfig`. Pinning the literal pins the salt with it: change
    /// either and every code already handed to a tester stops working.
    private static let sesameHash =
        "c0135615502c99a14cd3f80a9357ab775099d3aa8e8799680952493e1ff8d7c0"

    override func setUp() {
        super.setUp()
        suiteName = "probeta.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// A locked gate, regardless of the DEBUG default.
    private func lockedBeta() -> ProBeta {
        ProBeta(defaults: defaults, arguments: ["-proBetaLocked"])
    }

    // MARK: - The hash

    func testHashMatchesTheDocumentedShellOneLiner() {
        XCTAssertEqual(ProBeta.hash("sesame"), Self.sesameHash)
    }

    func testHashTrimsWhitespaceSoAPastedCodeStillMatches() {
        XCTAssertEqual(ProBeta.hash("  sesame\n"), ProBeta.hash("sesame"))
    }

    // MARK: - Unlocking

    func testTheCorrectCodeUnlocksAndPersists() {
        let beta = lockedBeta()
        XCTAssertFalse(beta.isUnlocked)

        XCTAssertTrue(beta.unlock(code: "sesame", against: Self.sesameHash))

        XCTAssertTrue(beta.isUnlocked)
        XCTAssertTrue(beta.isActive)
        XCTAssertEqual(defaults.object(forKey: ProBeta.storageKey) as? Bool, true,
                       "the latch outlives the process")
    }

    func testAWrongCodeDoesNotUnlockAndCounts() {
        let beta = lockedBeta()
        XCTAssertFalse(beta.unlock(code: "not it", against: Self.sesameHash))
        XCTAssertFalse(beta.isUnlocked)
        XCTAssertEqual(beta.failedTries, 1)
    }

    /// Blank hash (the committed default) means NO code opens the build —
    /// including the empty string, which is the classic fail-open bug.
    func testABlankHashNeverOpens() {
        let beta = lockedBeta()
        XCTAssertFalse(beta.unlock(code: "sesame", against: nil))
        XCTAssertFalse(beta.unlock(code: "", against: nil))
        XCTAssertFalse(beta.isUnlocked)
    }

    // MARK: - Offered (0086)

    /// The blank-hash contract, both halves: a blank or missing
    /// `ProBetaCodeHash` means no code opens the build (above) AND the beta is
    /// not offered — no code-entry row renders. Driven through the injectable
    /// parse so no test reads the host's Info.plist (whose hash depends on the
    /// build's xcconfig).
    func testABlankOrMissingHashMeansTheBetaIsNotOffered() {
        XCTAssertNil(ProBeta.shippedHash(in: nil))
        XCTAssertNil(ProBeta.shippedHash(in: [:]))
        XCTAssertNil(ProBeta.shippedHash(in: [ProBeta.infoPlistKey: ""]),
                     "blank is the committed free-launch default (0086)")
    }

    func testAPresentHashMeansTheBetaIsOffered() {
        XCTAssertEqual(ProBeta.shippedHash(in: [ProBeta.infoPlistKey: Self.sesameHash]),
                       Self.sesameHash)
    }

    // MARK: - Backoff

    func testFiveMissesBuyAMinuteOfRefusal() {
        let beta = lockedBeta()
        let t0 = Date(timeIntervalSince1970: 1_000_000)

        for _ in 1...5 {
            XCTAssertFalse(beta.unlock(code: "wrong", against: Self.sesameHash, now: t0))
        }
        XCTAssertNotNil(beta.lockedUntil)

        // The RIGHT code inside the window is still refused: the backoff is a
        // clamp on trying, not a scorer of tries.
        XCTAssertFalse(beta.unlock(code: "sesame", against: Self.sesameHash,
                                   now: t0.addingTimeInterval(30)))
        XCTAssertTrue(beta.unlock(code: "sesame", against: Self.sesameHash,
                                  now: t0.addingTimeInterval(61)))
        XCTAssertTrue(beta.isUnlocked)
    }

    // MARK: - isActive is the latch

    /// Until 2026-09-16 a live subscription outranked the latch here. There
    /// is no subscription any more: locking closes the product surfaces and
    /// the developer rows together.
    func testLockingClosesTheProductSurfacesToo() {
        let beta = lockedBeta()
        beta.unlock(code: "sesame", against: Self.sesameHash)
        XCTAssertTrue(beta.isActive)
        beta.lock()
        XCTAssertFalse(beta.isUnlocked)
        XCTAssertFalse(beta.isActive, "nothing outranks the latch any more")
        XCTAssertEqual(defaults.object(forKey: ProBeta.storageKey) as? Bool, false)
    }

    // MARK: - Defaults per build

    func testAFreshBuildStartsLocked() {
        XCTAssertFalse(ProBeta(defaults: defaults, arguments: []).isUnlocked)
    }

    func testDebugUnlockRequiresAnExplicitArgumentAndDoesNotPersist() {
        let beta = ProBeta(defaults: defaults, arguments: ["-proBetaUnlocked"])
        XCTAssertTrue(beta.isUnlocked)
        XCTAssertNil(defaults.object(forKey: ProBeta.storageKey))
        XCTAssertFalse(ProBeta(defaults: defaults, arguments: []).isUnlocked)
    }

    func testDebugLockWinsEvenWithAnExistingUnlockAndBothArguments() {
        defaults.set(true, forKey: ProBeta.storageKey)
        let beta = ProBeta(defaults: defaults,
                          arguments: ["-proBetaUnlocked", "-proBetaLocked"])
        XCTAssertFalse(beta.isActive)
        XCTAssertTrue(defaults.bool(forKey: ProBeta.storageKey),
                      "previewing must not erase an existing user's latch")
    }

    func testStoredDecisionsSurviveWhenNoDebugOverrideIsRequested() {
        defaults.set(true, forKey: ProBeta.storageKey)
        XCTAssertTrue(ProBeta(defaults: defaults, arguments: []).isUnlocked)
        defaults.set(false, forKey: ProBeta.storageKey)
        XCTAssertFalse(ProBeta(defaults: defaults, arguments: []).isUnlocked)
    }
}

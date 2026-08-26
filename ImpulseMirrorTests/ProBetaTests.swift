import XCTest
@testable import ImpulseMirror

/// The Pro beta gate (0075, re-keyed on owned-study by WP10). Everything here
/// drives `ProBeta` through its injectable seams — a scratch `UserDefaults`,
/// an explicit hash, an explicit clock, an explicit ownership answer — so no
/// test touches Info.plist, the store, or real time.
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
    private func lockedBeta(ownsStudy: Bool = false) -> ProBeta {
        ProBeta(defaults: defaults, arguments: ["-proBetaLocked"],
                ownsStudy: { ownsStudy })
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

    // MARK: - An owned study overrides the latch (3.1.1, consumable reading)

    func testAStudyOwningDeviceIsActiveWithoutTheCode() {
        let beta = lockedBeta(ownsStudy: true)
        XCTAssertFalse(beta.isUnlocked,
                       "paying does not hand anyone the developer tools")
        XCTAssertTrue(beta.isActive,
                      "a buyer or restorer always reaches their studies and Restore")
    }

    func testLockingKeepsAStudyOwningDeviceActive() {
        let beta = lockedBeta(ownsStudy: true)
        beta.unlock(code: "sesame", against: Self.sesameHash)
        beta.lock()
        XCTAssertFalse(beta.isUnlocked)
        XCTAssertTrue(beta.isActive)
        XCTAssertEqual(defaults.object(forKey: ProBeta.storageKey) as? Bool, false)
    }

    // MARK: - Defaults per build

    /// These compile only in DEBUG, which is the only configuration the suite
    /// runs in. The Release default (locked, full stop) is the `#else` branch
    /// of the same three lines in `ProBeta.init` — reviewed there, and proven
    /// on-device by the validation checklist's fresh-Release-install step.
    func testADebugBuildStartsUnlocked() {
        let beta = ProBeta(defaults: defaults, arguments: [], ownsStudy: { false })
        XCTAssertTrue(beta.isUnlocked)
    }

    func testProBetaLockedArgumentPreviewsTheShippedDefault() {
        let beta = lockedBeta()
        XCTAssertFalse(beta.isUnlocked)
        XCTAssertFalse(beta.isActive)
    }

    /// A stored decision beats the launch-argument default in BOTH directions:
    /// an unlocked device stays unlocked across launches, and a `lock()` is
    /// not undone by the next DEBUG launch.
    func testAStoredValueOutranksTheArguments() {
        defaults.set(true, forKey: ProBeta.storageKey)
        XCTAssertTrue(lockedBeta().isUnlocked)

        defaults.set(false, forKey: ProBeta.storageKey)
        let beta = ProBeta(defaults: defaults, arguments: [], ownsStudy: { false })
        XCTAssertFalse(beta.isUnlocked)
    }
}

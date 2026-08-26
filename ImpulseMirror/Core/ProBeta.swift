import CryptoKit
import Foundation
import Observation

/// The Pro beta latch (0075, re-keyed for studies by WP10): whether this
/// device may see payments, the study pipeline, and the Release-visible
/// developer rows.
///
/// The paid loop ships **present but not offered**: a fresh App Store install
/// shows no Studies section (a code-entry row stands in its place), no
/// start-a-study card on the home, and never wakes the study pipeline — so
/// it neither calls the desk nor settles transactions. The code itself never
/// ships in the binary: it lives in plain text in the (private) repo — next
/// to `PRO_BETA_CODE_HASH` in `Signing.xcconfig` — and only
/// `SHA256(salt+code)` reaches Info.plist. Every build from the repo
/// therefore accepts the committed code (decided 2026-08-22; the pre-launch
/// blank default that shipped CI and clean clones locked-for-everyone is
/// gone, though a blank hash still means "no code opens this build").
///
/// Two deliberate reads, two audiences:
/// - `isActive` — what the product surfaces and the wake sources check. It is
///   `isUnlocked` OR "this device owns a study" (0075's entitlement override,
///   reinterpreted for consumables: `StudyStore.hasEverProvisionedStudy` — a
///   purchased `Study` row or a vaulted credit). A buyer, or a restorer who
///   ran the ledger re-issue path (`StudyPurchase.restore`), always reaches
///   their studies and the Restore row (guideline 3.1.1), code or no code.
/// - `isUnlocked` — the latch alone, which is what the Developer rows and the
///   demo-study row check: paying does not hand anyone the developer tools.
///
/// The latch is per-device UserDefaults on purpose (0065's rule considered:
/// "has this device been shown the beta" is genuinely device state, and an
/// owned study is store-backed state that opens the product surfaces on its
/// own). It protects nothing secret — the worst a brute-forced code yields is
/// a paywall — so a hash plus a small backoff is the whole defence; a server
/// round-trip would be theatre.
///
/// DEBUG builds start unlocked so nothing about the development loop, the
/// preview launch arguments, or the verify harnesses changes; pass
/// `-proBetaLocked` to preview the shipped locked state.
///
/// The unit-test host launches with `-proBetaLocked` (it is in
/// `ImpulseMirror.xctestplan`'s shared arguments), and that is load-bearing,
/// not cosmetic: an *unlocked* host app runs the launch wake during a test
/// run and provisions against the real desk, and
/// `ProvisionedKey.inFlightGrant` then coalesces a test's stubbed
/// provisioning onto the host's production one — the test inherits whatever
/// the production desk said. A locked host never provisions, so the tests
/// own the desk protocol outright.
@MainActor
@Observable
final class ProBeta {
    static let shared = ProBeta()

    /// Pinned as a literal by `StoredValueTests` — renaming it silently
    /// relocks every unlocked device.
    static let storageKey = "proBeta.unlocked"
    /// The Info.plist key `project.yml` fills from `PRO_BETA_CODE_HASH`.
    /// Pinned by `StoredValueTests` too: renaming one side of the channel
    /// silently ships a permanently locked build.
    static let infoPlistKey = "ProBetaCodeHash"
    /// Versioned so a future rotation can invalidate every old code by
    /// changing the salt rather than hunting down hashes.
    private static let salt = "com.impulsemirror.probeta.v1"
    /// Five misses buy a minute of refusal. Enough to make a thumb-guess
    /// tedious; not pretending to be a vault (see the doc comment).
    private static let maxTries = 5
    private static let backoff: TimeInterval = 60

    private let defaults: UserDefaults
    /// Injectable so the tests can stand a study-owning device up without a
    /// store; the default reads the same StudyStore every product surface
    /// reads. (In the `-proBetaLocked` test host this consults the HOST's own
    /// store and keychain vault — which is why `StudyPurchaseTests` clears
    /// `StudyCreditVault` around its vault cases: a leftover credit would
    /// activate the host mid-suite.)
    private let ownsStudy: @MainActor () -> Bool

    private(set) var isUnlocked: Bool {
        didSet { defaults.set(isUnlocked, forKey: Self.storageKey) }
    }
    private(set) var failedTries = 0
    private(set) var lockedUntil: Date?

    /// What the product surfaces and the wake sources read. A device that
    /// bought a study is never locked out of it (3.1.1, the consumable
    /// reading). Note `ownsStudy` is a plain closure over the store, not
    /// observed state: a body that must re-render when ownership changes
    /// (the restore flow) owns that refresh itself.
    var isActive: Bool {
        isUnlocked || ownsStudy()
    }

    init(defaults: UserDefaults = .standard,
         arguments: [String] = CommandLine.arguments,
         ownsStudy: @escaping @MainActor () -> Bool = {
             StudyStore.shared.hasEverProvisionedStudy
         }) {
        self.defaults = defaults
        self.ownsStudy = ownsStudy
        if let stored = defaults.object(forKey: Self.storageKey) as? Bool {
            isUnlocked = stored
        } else {
            // First read on this device. DEBUG starts unlocked so the whole
            // development loop is unchanged; `-proBetaLocked` previews the
            // shipped default, which is locked, full stop.
            #if DEBUG
            isUnlocked = !arguments.contains("-proBetaLocked")
            #else
            isUnlocked = false
            #endif
        }
    }

    /// The shipped hash, or nil when the xcconfig left it blank — and blank
    /// means *no code opens this build*, not "any code does". Nonisolated so
    /// it can stand as `unlock`'s default argument (default arguments are
    /// evaluated outside the actor).
    nonisolated static var shippedHash: String? {
        let value = Bundle.main.infoDictionary?[infoPlistKey] as? String
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    /// Lowercased hex of SHA256(salt + trimmed code) — the exact output of
    /// the one-liner documented next to `PRO_BETA_CODE_HASH` in
    /// `Signing.xcconfig`, so the hash in the local override can be produced
    /// without running the app.
    nonisolated static func hash(_ code: String) -> String {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let digest = SHA256.hash(data: Data((salt + trimmed).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Try a code. Pure on its inputs (`against`, `now`) so the tests drive it
    /// without an Info.plist or a clock.
    @discardableResult
    func unlock(code: String,
                against hash: String? = ProBeta.shippedHash,
                now: Date = Date()) -> Bool {
        if let until = lockedUntil {
            guard now >= until else { return false }
            lockedUntil = nil
        }
        guard let hash, Self.hash(code) == hash else {
            failedTries += 1
            if failedTries >= Self.maxTries {
                lockedUntil = now.addingTimeInterval(Self.backoff)
                failedTries = 0
            }
            return false
        }
        failedTries = 0
        isUnlocked = true
        return true
    }

    /// Relock. Product surfaces stay visible while this device owns a study
    /// (`isActive` still true); the developer rows disappear immediately.
    func lock() {
        isUnlocked = false
    }
}

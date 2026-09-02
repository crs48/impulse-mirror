import CryptoKit
import Foundation
import Observation

/// The Pro beta latch (0075): whether this device may see payments, the weekly
/// review pipeline, and the Release-visible developer rows.
///
/// The paid loop ships **present but not offered**: a fresh App Store install
/// shows no Subscription section, no home invitation, and never wakes the
/// review pipeline — so it neither calls the desk nor accrues failed weeks.
/// A `Pro beta` row in Settings is the only trace, and it asks for an access
/// code. The code itself never ships in the binary: it lives in plain text in
/// the (private) repo — in a comment next to `PRO_BETA_CODE_HASH` in
/// `Signing.xcconfig` — and only `SHA256(salt+code)` reaches Info.plist.
/// Since 0086 the committed hash is BLANK: the free launch is not offered the
/// beta at all (`isOffered` below hides the code-entry row, and no code opens
/// the build). Internal builds that need the beta set the hash in
/// `Signing.local.xcconfig`.
///
/// Two deliberate reads, two audiences:
/// - `isActive` — what the product surfaces and the wake sources check. It is
///   `isUnlocked` OR "a subscription is currently entitled": an offer-code
///   redemption, a restore, or Family Sharing must always surface Manage /
///   Cancel / Restore (guideline 3.1.1), code or no code.
/// - `isUnlocked` — the latch alone, which is what the Developer rows check:
///   paying does not hand anyone the developer tools.
///
/// The latch is per-device UserDefaults on purpose (0065's rule considered:
/// "has this device been shown the beta" is genuinely device state, and
/// entitlement already opens the product surfaces on every device). It
/// protects nothing secret — the worst a brute-forced code yields is a
/// paywall — so a hash plus a small backoff is the whole defence; a server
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
    /// Injectable so the tests can stand an entitled device up without
    /// StoreKit; the default reads the same cache every view reads.
    private let entitled: @MainActor () -> Bool

    private(set) var isUnlocked: Bool {
        didSet { defaults.set(isUnlocked, forKey: Self.storageKey) }
    }
    private(set) var failedTries = 0
    private(set) var lockedUntil: Date?

    /// What the product surfaces and the wake sources read. An entitled
    /// subscriber is never locked out of their own plan (3.1.1) — but note
    /// this reads the `EntitlementState` cache, which is nil until the first
    /// `refresh()`; the launch path refreshes before anything gated renders.
    var isActive: Bool {
        isUnlocked || entitled()
    }

    init(defaults: UserDefaults = .standard,
         arguments: [String] = CommandLine.arguments,
         entitled: @escaping @MainActor () -> Bool = {
             EntitlementState.shared.snapshot?.isEntitled == true
         }) {
        self.defaults = defaults
        self.entitled = entitled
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
    /// evaluated outside the actor — the same note as
    /// `WeeklyReviewStatus.describe`'s).
    nonisolated static var shippedHash: String? {
        shippedHash(in: Bundle.main.infoDictionary)
    }

    /// The parse behind `shippedHash`, on an explicit dictionary so the tests
    /// can pin the blank-and-missing cases without an Info.plist.
    nonisolated static func shippedHash(in info: [String: Any]?) -> String? {
        guard let value = info?[infoPlistKey] as? String, !value.isEmpty else { return nil }
        return value
    }

    /// Whether this build offers the Pro beta at all — the visibility half of
    /// the blank-hash contract (0086). A blank `PRO_BETA_CODE_HASH` always
    /// meant "no code opens this build"; this completes it: no code-entry row
    /// renders either, so the free launch ships with no visible trace of the
    /// paid loop. Deliberately does NOT consult `isActive` — an entitled
    /// device still reaches its subscription (3.1.1) via `ProBetaSection`'s
    /// `isActive` branch, offered or not.
    nonisolated static var isOffered: Bool { shippedHash != nil }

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

    /// Relock. Product surfaces stay visible while an entitlement is live
    /// (`isActive` still true); the developer rows disappear immediately.
    func lock() {
        isUnlocked = false
    }
}

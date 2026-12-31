import Foundation
import SwiftData

/// One distinct attempt to use a tracked app — a cooldown-bounded *session*, not a raw
/// tap (0045, slimmed 0054). Repeated foregrounds inside the same cooldown window are
/// the same reach; they are not recorded separately (whether a reach "opened" is not a
/// metric this product tracks — 0054 removed the `Open` child model entirely).
///
/// The firing shapes map onto this cleanly:
///
/// - **asked** — the question was shown, on screen or as a notification
///   (`intercepted == true`). A reach the instant it shows, whether or not the user
///   writes anything.
/// - **cooldown** — the app opened inside the window a prior reach left; the same
///   reach, nothing new recorded.
/// - **not asked** — the app opened without a question (`intercepted == false`):
///   still a reach. The mirror was paused, all of it (0035) or just this app (0067),
///   it only counts (0090), or its screen had opened a short time before and this
///   device sends no notifications (0094). Each silences the question, never the
///   tracking.
///
/// `surface` records how it was triggered ("appIntent", "byHand", "manual", …).
/// Reflection text — the user's own words, the *reason* — lives here and nowhere
/// else (0045). What we keep is exactly what we care about: reaches, reasons, times.
@Model
final class Reach {
    var id: UUID = UUID()
    var target: Target?
    /// The website this reach was for (0033) — set instead of `target` when the Safari
    /// extension triggered it (`surface == "safariExt"`).
    var webTarget: WebTarget?
    var at: Date = Date()
    var surface: String = Surface.appIntent.rawValue   // "appIntent" | "safariExt" | …
    /// Whether the question was shown at this reach, on screen or as a
    /// notification. It does NOT mean blocked, and nothing records whether they
    /// went on. The export says `question` and `asked` instead, because this name
    /// was read as "they did not open the app" (0094).
    var intercepted: Bool = true
    /// The user's words (free-form); nil = skipped / not asked.
    ///
    /// **The one field marked for cloud encryption** (0065, SchemaV3). It
    /// changes nothing locally — the option governs only how the value would
    /// be written to CloudKit, where it lands in `CKRecord.encryptedValues`
    /// (keyed from the user's iCloud Keychain, end-to-end under Advanced Data
    /// Protection). Declared now rather than when sync ships because
    /// encryption status is part of the deployed CloudKit schema: a field that
    /// ever reaches production unencrypted can never be flipped afterwards.
    @Attribute(.allowsCloudEncryption) var reflection: String?
    var inputMethod: String?       // "typed" | "spoken" | "buttons" | "mixed"; nil when there are no words

    init(target: Target? = nil,
         webTarget: WebTarget? = nil,
         at: Date,
         surface: String = Surface.appIntent.rawValue,
         intercepted: Bool,
         reflection: String? = nil,
         inputMethod: String? = nil) {
        self.id = UUID()
        self.target = target
        self.webTarget = webTarget
        self.at = at
        self.surface = surface
        self.intercepted = intercepted
        self.reflection = reflection
        self.inputMethod = inputMethod
    }
}


/// Every surface that can start a reach — the closed provenance vocabulary,
/// typed at last (0054). Raw values are the historical strings, so existing
/// rows read back losslessly. Storage stays a `String` (a stored-type change
/// would be a needless migration); writers go through `.rawValue` and readers
/// through `Reach.surfaceKind`.
enum Surface: String, CaseIterable {
    case appIntent          // the per-app Shortcuts automation
    case safariExt          // the Safari extension's interstitial
    case deepLink           // impulsemirror:// deep link
    case macAppOpen         // macOS activation observer
    /// A reflection the user started deliberately from the mirror (0035):
    /// journaling, not a reach for the app — never counted (0054). The
    /// counting rule lives in `MirrorStats.reaches`.
    case manual
    /// "I'm reaching for it", tapped on a mirror the person named themself
    /// (0094). A reach like any other, so it counts; `manual` beside it is
    /// journaling and does not.
    case byHand
    /// The "Reflect After Closing" notification (0087): a session note, not a
    /// reach. The session's reach was already recorded at the open, so this
    /// row exists to carry the user's words about time already spent, and it
    /// never counts (`MirrorStats.reaches`, same category as `manual`).
    /// Rows are minted by an inline reply or by the tapped-through screen
    /// appearing — so a tapped-then-abandoned question
    /// leaves a wordless row, the same residue a skipped intercept leaves, in
    /// no count and no journal. The export lists it under `otherNotes`.
    case closeIntent
    // 0072 — `onboardingDemo` lived here until the first-run rebuild. It was
    // the old walkthrough's fake intercept, and `QuickReflectionView.isDemo`
    // short-circuited all three of that screen's writes, so no stored row ever
    // carried it. A true purge, not a rename of live data.
    case preview            // DEBUG launch-argument preview
    case demoSeed           // DEBUG seeded screenshot data
}

/// `Reach.inputMethod` — provenance of the words. Deliberately kept (0054,
/// Ananta): exported today, and destined for the report digest as a
/// LOW-PRIORITY hint — dictated text has a different error profile than typed
/// (homophones, run-ons), and telling the model which it was licenses reading
/// through transcription garble instead of quoting it literally.
enum InputMethod: String, CaseIterable {
    case typed              // keyboard only
    case spoken             // recorded + transcribed, no manual edits
    /// The guided drawer's chips composed the whole sentence and the user
    /// saved it untouched (0071). The text on the reach is prose THIS APP
    /// wrote out of their choices, and that distinction has one live
    /// consequence: the weekly review's `ownWords` card must not quote it
    /// back as their own words (`WeeklyDigest.quotableAnswers`).
    ///
    /// The moment they type or speak into it, it stops being this and becomes
    /// `mixed` — they made it theirs, and a `mixed` reflection IS quotable.
    case buttons
    case mixed              // more than one of the above contributed

    /// Which of the four a reflection is, from what actually contributed to
    /// it (0071). A static function rather than a switch inside the intercept
    /// so the truth table is testable without standing up a view — it has four
    /// cases and one of them (`buttons`) decides whether the weekly review may
    /// quote the words, which is too much to leave un-pinned.
    ///
    /// Keyboard-only is the default for the "nothing contributed" row: an
    /// empty reflection never reaches storage, so that row is unreachable, and
    /// `typed` is the honest answer for a field someone opened and left alone.
    static func resolve(voice: Bool, keyboard: Bool, guided: Bool) -> InputMethod {
        switch (voice, keyboard, guided) {
        case (false, false, true):  return .buttons
        case (true, false, false):  return .spoken
        case (false, true, false):  return .typed
        case (false, false, false): return .typed
        default:                    return .mixed
        }
    }
}

extension Surface {
    /// Did a tap inside Impulse Mirror start this reflection (0094)? Everything
    /// else arrives from outside (an automation, a link, a notification), and
    /// the screens underneath stand down for it. One answer, because four
    /// places asked it and each spelled out `manual` alone.
    var startsInApp: Bool {
        switch self {
        case .manual, .byHand:
            return true
        case .appIntent, .safariExt, .deepLink, .macAppOpen, .closeIntent,
             .preview, .demoSeed:
            return false
        }
    }
}

extension PendingReflection {
    /// False for a string that is not a `Surface`: the incomplete-setup screen
    /// has one of its own, and it too is an arrival from outside.
    var startsInApp: Bool { Surface(rawValue: surface)?.startsInApp ?? false }
}

extension Reach {
    /// The typed surface, when the stored string is a known one. Optional on
    /// purpose: an old export or store may carry a string this build no longer
    /// writes, and that must degrade, not trap.
    var surfaceKind: Surface? { Surface(rawValue: surface) }
    var inputKind: InputMethod? { inputMethod.flatMap(InputMethod.init(rawValue:)) }
}

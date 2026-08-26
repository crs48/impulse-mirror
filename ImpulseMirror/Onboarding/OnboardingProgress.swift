import Foundation
import Observation

/// Everything about the onboarding funnel that outlives the process (0072,
/// rebuilt around the five-step study funnel by 0082/0083 WP8).
///
/// The step is persisted because the flow **leaves the app** twice: the
/// purchase step hands off to the App Store sheet, and the setup step sends
/// the user to Shortcuts to build an automation by hand. iOS may kill us
/// during either. Coming back to the start after paying for a study would be the
/// worst moment in the product, so every step is a resume point:
///
/// - killed anywhere → relaunch resumes at that step (`OnboardingGate`
///   signal 2);
/// - killed mid-baseline → the answered questions are already on disk
///   (`StudyStore.recordBaselineAnswer` saves per answer) and the survey
///   re-opens on the first unanswered card;
/// - killed after purchase, before the automation walk finishes → the
///   `Study` row (state `purchased`) and the vaulted credit both survive,
///   and the flow resumes at step 5 with the credit safe.
///
/// The one deliberate NON-resume point: the demo (step 2). A demo answer is
/// memory-only by the quarantine rule (0082 finding 5 — no `Reach` row, no
/// row at all), so a kill mid-demo resumes at the demo's first screen. That
/// is the correct cost of zero persistence, not an oversight.
///
/// It is `String`-backed, not `Int`-backed: a raw value that means something
/// is a raw value a later insertion cannot silently renumber. An unknown
/// value — a store written by a build with a different vocabulary — clamps to
/// `.carousel` rather than trapping.
///
/// The key namespace is still `firstRun.*` (0072); the funnel adds two keys
/// (`appName`, `packId`) for the choice that steps 2–4 need before any
/// `Target` row exists — the picker no longer creates one (the store must
/// hold NOTHING until purchase, so the demo's zero-rows rule is checkable
/// against an empty store, not a store with one row the funnel minted early).
@MainActor
@Observable
final class OnboardingProgress {
    static let shared = OnboardingProgress()

    /// Where the user is in the flow. The five design steps (0082 screens
    /// 1a–1h) plus the carousel's single remaining frame ahead of them.
    enum Step: String, CaseIterable {
        case carousel      // one frame of value, then the funnel
        case pickApp       // step 1 · pick one app (1a/1b)
        case demo          // step 2 · the demo mirror (1c–1e)
        case baseline      // step 3 · three pack-authored questions (1f/1g)
        case purchase      // step 4 · the paywall (1h)
        case setup         // step 5 · the Shortcuts connect walk (0084)
    }

    private enum Keys {
        static let step      = "firstRun.step"
        static let target    = "firstRun.setupTargetId"
        static let completed = "firstRun.completed"
        static let appName   = "firstRun.appName"
        static let packId    = "firstRun.packId"
    }

    var step: Step {
        didSet { UserDefaults.standard.set(step.rawValue, forKey: Keys.step) }
    }

    /// The chosen app's catalog name, held from step 1 until purchase mints
    /// the `Target`. A name rather than an id because before purchase there
    /// is deliberately no row to point at; `StudyCatalog` resolves it back to
    /// an entry on resume, and an unresolvable name (a catalog rename between
    /// builds) recovers to the picker.
    var chosenAppName: String? {
        didSet { UserDefaults.standard.set(chosenAppName, forKey: Keys.appName) }
    }

    /// The resolved pack id for the choice (`instagram`, or
    /// `social_feed_default`) — persisted beside the name so a resumed funnel
    /// runs the same pack it started under.
    var chosenPackId: String? {
        didSet { UserDefaults.standard.set(chosenPackId, forKey: Keys.packId) }
    }

    /// The Mirror being set up in step 5, held across the trip to Shortcuts.
    /// A UUID rather than the `Target`: the object does not survive a
    /// relaunch, and the id is the thing Shortcuts automations pin anyway
    /// (0065). Set at purchase, when the row is finally minted.
    var setupTargetId: UUID? {
        didSet { UserDefaults.standard.set(setupTargetId?.uuidString, forKey: Keys.target) }
    }

    /// Set by the flow's exits: the automation verified (or step 5 skipped
    /// for an already-verified target), "Set up later" on the connect walk,
    /// or the paywall's "Not yet" decline — which completes onboarding
    /// WITHOUT a study (browse mode is the home's business, not the
    /// funnel's).
    var completed: Bool {
        didSet { UserDefaults.standard.set(completed, forKey: Keys.completed) }
    }

    private init() {
        let d = UserDefaults.standard
        completed = d.bool(forKey: Keys.completed)
        step = d.string(forKey: Keys.step).flatMap(Step.init(rawValue:)) ?? .carousel
        setupTargetId = d.string(forKey: Keys.target).flatMap(UUID.init)
        chosenAppName = d.string(forKey: Keys.appName)
        chosenPackId = d.string(forKey: Keys.packId)
    }

    func advance(to next: Step) { step = next }

    /// Record step 1's choice in one move, so the two fields can never be
    /// half-written across a kill.
    func recordChoice(appName: String, packId: String) {
        chosenAppName = appName
        chosenPackId = packId
    }

    /// The developer-panel replay: back to the top, and forget everything the
    /// last run chose.
    func restart() {
        completed = false
        step = .carousel
        setupTargetId = nil
        chosenAppName = nil
        chosenPackId = nil
    }
}

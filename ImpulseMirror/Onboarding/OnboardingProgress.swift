import Foundation
import Observation

/// Everything about first-run onboarding that outlives the process (0072).
///
/// The step is persisted because the flow **leaves the app**: the Shortcuts
/// page sends the user to Shortcuts to build an automation by hand, and iOS
/// may kill us while they are gone. Coming back to page one of the carousel
/// after that would be the worst moment in the product.
///
/// It is `String`-backed, not `Int`-backed: a raw value that means something
/// is a raw value a later insertion cannot silently renumber. An unknown
/// value — a store written by a build with a different vocabulary — clamps to
/// `.carousel` rather than trapping.
///
/// The carousel's own page index is deliberately NOT here. It is view state:
/// killed mid-carousel, resuming at page one is right for four screens of
/// reading, and it never leaves the app.
///
/// The key namespace is new (`firstRun.*`), not the pre-0072 `onboarding.*`
/// one. Those keys belonged to a different flow with a different step
/// vocabulary, and `LegacyCleanup` removes them outright rather than carrying
/// them across.
@MainActor
@Observable
final class OnboardingProgress {
    static let shared = OnboardingProgress()

    /// Where the user is in the flow. The carousel is one step, not four.
    enum Step: String, CaseIterable {
        case carousel      // the four value pages
        case pickApp       // "Create Your First Mirror"
        /// 0088 — "Choose a Mirror Style". Between picking the app and
        /// connecting it: the choice is about the mirror, and the Shortcuts
        /// walk that follows is the same six steps whichever style is
        /// picked. A new raw value inserted into a String-backed enum, which
        /// is exactly what the String backing was for — an unknown value
        /// clamps to `.carousel` rather than renumbering anything.
        case pickStyle     // "Choose a Mirror Style"
        case setup         // "Connect it with Apple Shortcuts"
    }

    private enum Keys {
        static let step      = "firstRun.step"
        static let target    = "firstRun.setupTargetId"
        static let completed = "firstRun.completed"
    }

    var step: Step {
        didSet { UserDefaults.standard.set(step.rawValue, forKey: Keys.step) }
    }

    /// The Mirror being set up, held across the trip to Shortcuts. A UUID
    /// rather than the `Target`: the object does not survive a relaunch, and
    /// the id is the thing Shortcuts automations pin anyway (0065).
    var setupTargetId: UUID? {
        didSet { UserDefaults.standard.set(setupTargetId?.uuidString, forKey: Keys.target) }
    }

    /// Set by the one exit from the flow. There is no Skip (Ananta,
    /// 2026-08-13): the app does nothing until a Mirror exists and its
    /// automation is built, so skipping delivered someone to an empty home
    /// screen. "Set up later" on the Shortcuts page is the one escape, and it
    /// arrives here having already created the Mirror.
    var completed: Bool {
        didSet { UserDefaults.standard.set(completed, forKey: Keys.completed) }
    }

    private init() {
        let d = UserDefaults.standard
        completed = d.bool(forKey: Keys.completed)
        step = d.string(forKey: Keys.step).flatMap(Step.init(rawValue:)) ?? .carousel
        setupTargetId = d.string(forKey: Keys.target).flatMap(UUID.init)
    }

    func advance(to next: Step) { step = next }

    /// The developer-panel replay: back to the top, and forget the Mirror the
    /// last run was setting up.
    func restart() {
        completed = false
        step = .carousel
        setupTargetId = nil
    }
}

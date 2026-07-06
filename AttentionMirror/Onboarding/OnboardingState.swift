import Foundation
import Observation

/// Persisted first-run onboarding state (0011). Survives the user leaving the app
/// for Shortcuts and for the target app during the live test.
@MainActor
@Observable
final class OnboardingState {
    static let shared = OnboardingState()

    private let completedKey = "onboarding.completed"
    private let stepKey = "onboarding.step"
    private let targetKey = "onboarding.setupTargetId"

    private init() {
        let d = UserDefaults.standard
        completed = d.bool(forKey: completedKey)
        step = Step(rawValue: d.integer(forKey: stepKey)) ?? .welcome
        setupTargetId = (d.string(forKey: targetKey)).flatMap(UUID.init)
    }

    var completed: Bool {
        didSet { UserDefaults.standard.set(completed, forKey: completedKey) }
    }

    /// The current step, and the app being connected — both persisted so the flow
    /// resumes correctly even if iOS kills the app while the user is in Shortcuts
    /// or the target app during the live test (0011).
    var step: Step {
        didSet { UserDefaults.standard.set(step.rawValue, forKey: stepKey) }
    }
    var setupTargetId: UUID? {
        didSet { UserDefaults.standard.set(setupTargetId?.uuidString, forKey: targetKey) }
    }

    enum Step: Int, CaseIterable {
        // One per-app setup step (0031): pick an app, then set up + test its automation
        // in a single reusable surface (AppSetupView).
        case welcome, demo, pickApp, setup, done

        var progress: Double { Double(rawValue + 1) / Double(Step.allCases.count) }
    }

    func advance() {
        if let next = Step(rawValue: step.rawValue + 1) { step = next }
    }

    func finish() { completed = true }

    /// Replay from the home menu.
    func restart() {
        step = .welcome
        setupTargetId = nil
        completed = false
    }
}

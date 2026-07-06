import SwiftUI

/// The single wiring table for interactive probe widgets (0027). Adding a widget is
/// three mechanical steps: a `ProbeKind` case ([`Probe.swift`]), a card `View`, and a
/// row here — its **inline card** plus **how its answer renders** as a bubble. Keeps
/// the render switch and the answered-bubble display from drifting apart (they used to
/// live in two files). `ProbeCard` and `AnsweredProbeBubble` both defer here.
enum ProbeWidgetRegistry {

    /// The inline interactive card for a probe — the one-tap μEMA the chat renders.
    @ViewBuilder
    static func card(for probe: Probe,
                     onAnswer: @escaping (ProbeAnswer) -> Void,
                     onSkip: @escaping () -> Void) -> some View {
        switch probe.kind {
        case .moodMeter:     MoodMeterCard(onAnswer: onAnswer)
        case .energyBattery: EnergyBatteryCard(onAnswer: onAnswer)
        case .slider:        SliderProbeCard(signalKey: probe.signalKey, onAnswer: onAnswer)
        case .socialBattery: SocialBatteryCard(onAnswer: onAnswer)
        case .emoji:         EmojiProbe(onAnswer: onAnswer)
        case .emotionWheel:  EmotionWheelCard(onAnswer: onAnswer)
        case .bodyMap:       BodyMapCard(onAnswer: onAnswer)
        case .thisOrThat:    ThisOrThatCard(options: probe.options, onAnswer: onAnswer)
        case .breathPacer:   BreathPacerCard(onAnswer: onAnswer, onSkip: onSkip)
        case .commitDial:    CommitDialCard(onAnswer: onAnswer)
        }
    }

    /// The answered-bubble label + icon for a captured signal key (0025/0027).
    static func display(signalKey: String) -> (name: String, symbol: String) {
        switch signalKey {
        case "mood":       return ("Mood", "face.smiling")
        case "energy":     return ("Energy", "bolt.fill")
        case "hydration":  return ("Hydration", "drop.fill")
        case "hunger":     return ("Hunger", "fork.knife")
        case "social":     return ("Socializing", "person.2.fill")
        case "body":       return ("Body", "figure.stand")
        case "wiredtired": return ("Right now", "arrow.left.arrow.right")
        case "breath":     return ("Breath", "wind")
        case "commitment": return ("How sure", "checkmark.seal.fill")
        default:           return ("Noted", "checkmark.circle")
        }
    }

    /// Which kinds show a fill meter in the answered bubble (continuous/scale values).
    static func showsMeter(_ kind: ProbeKind) -> Bool {
        switch kind {
        case .energyBattery, .slider, .moodMeter, .commitDial: return true
        default: return false
        }
    }
}

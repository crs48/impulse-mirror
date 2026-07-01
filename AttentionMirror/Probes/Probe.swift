import Foundation

/// The interactive-module vocabulary (0025) — each `ProbeKind` is a small, tap-only
/// inline card that captures a momentary-state signal. Foundation-only (no SwiftData /
/// SwiftUI) so the dialogue reachability checker can validate probe ids standalone.
enum ProbeKind: String, CaseIterable, Hashable {
    case moodMeter      // valence × energy grid (flagship)
    case emoji          // the light mood scale (the close feeling tap)
    case energyBattery  // a tappable battery meter
    case slider         // 0…1 — hydration / hunger / generic
    case socialBattery  // alone ↔ surrounded (segments)
    // 0027 — the richer widget wave. Each stays a one-tap μEMA.
    case emotionWheel   // Plutchik-lite ring — a *named* feeling + valence/arousal
    case bodyMap        // tap where you feel it → a region tag
    case thisOrThat     // a playful A/B fork (uses `Probe.options`)
    case breathPacer    // a 3-breath pacing ring (a mini breather)
    case commitDial     // "how sure are you?" 0…1 — a close-of-session dial
}

/// A probe = a kind of widget + the prompt + the signal it writes + its pack. Packs
/// are opt-in (`ProbeSettings`); `contextHints` let the scheduler weight by moment.
struct Probe: Identifiable, Hashable {
    let id: String
    let kind: ProbeKind
    let prompt: String
    let signalKey: String
    let packId: String
    var weight: Double = 1
    var contextHints: Set<Context> = []
    /// 0027 — the two labels a `thisOrThat` widget offers (ignored by other kinds).
    var options: [String] = []
    /// 0027 — may the scheduler weave this as a random *interlude*? Some widgets
    /// (the breath pacer, the commitment dial) only make sense as authored tree
    /// nodes, not a surprise mid-session — those set this false.
    var interludeEligible: Bool = true

    enum Context: Hashable { case lateNight, mealtime, longGap }
}

/// The first-party probes, grouped into opt-in packs — mirrors `CheckInCatalog`.
/// Body map / multi-select / this-or-that are noted fast-follows (0025).
enum ProbeCatalog {
    static let all: [Probe] = [
        Probe(id: "mood.meter",  kind: .moodMeter,     prompt: "Where are you right now?",
              signalKey: "mood",      packId: "mood"),
        Probe(id: "energy.batt", kind: .energyBattery, prompt: "How's your energy right now?",
              signalKey: "energy",    packId: "energy",    contextHints: [.lateNight]),
        Probe(id: "hydration",   kind: .slider,        prompt: "How hydrated do you feel?",
              signalKey: "hydration", packId: "hydration", contextHints: [.lateNight]),
        Probe(id: "hunger",      kind: .slider,        prompt: "How hungry are you, honestly?",
              signalKey: "hunger",    packId: "hunger",    contextHints: [.mealtime]),
        Probe(id: "social.now",  kind: .socialBattery, prompt: "Around people right now, or solo?",
              signalKey: "social",    packId: "social"),
        // 0027 — the richer widget wave.
        Probe(id: "emotion.wheel", kind: .emotionWheel, prompt: "If you had to name it — what's the feeling?",
              signalKey: "mood",       packId: "mood"),
        Probe(id: "body.map",      kind: .bodyMap,      prompt: "Where do you feel it right now?",
              signalKey: "body",       packId: "body"),
        Probe(id: "wired.tired",   kind: .thisOrThat,   prompt: "Honestly, which is it right now?",
              signalKey: "wiredtired", packId: "energy", contextHints: [.lateNight],
              options: ["Wired", "Tired"]),
        Probe(id: "breath.three",  kind: .breathPacer,  prompt: "Three slow breaths before you decide?",
              signalKey: "breath",     packId: "breath", interludeEligible: false),
        Probe(id: "commit.sure",   kind: .commitDial,   prompt: "How sure are you about opening it?",
              signalKey: "commitment", packId: "commitment", interludeEligible: false),
    ]

    /// Every distinct pack id, in catalog order.
    static let packIds: [String] = {
        var seen: Set<String> = []
        return all.compactMap { seen.insert($0.packId).inserted ? $0.packId : nil }
    }()

    static func probe(_ id: String) -> Probe? { all.first { $0.id == id } }
    static func pack(_ id: String) -> [Probe] { all.filter { $0.packId == id } }
}

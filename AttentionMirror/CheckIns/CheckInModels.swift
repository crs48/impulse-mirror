import Foundation
import SwiftData
import Observation

/// A logged check-in outcome (0004). **Skip and ignore are first-class** — "you
/// skip 90% of afternoon check-ins" is a real mirror signal.
@Model
final class CheckInResponse {
    @Attribute(.unique) var id: UUID
    var itemId: String
    var packId: String
    var value: String?         // nil for skipped / ignored
    var status: String         // "answered" | "skipped" | "ignored"
    var createdAt: Date

    init(itemId: String, packId: String, value: String?, status: String) {
        self.id = UUID()
        self.itemId = itemId
        self.packId = packId
        self.value = value
        self.status = status
        self.createdAt = Date()
    }
}

enum CheckInResponseKind { case emoji, yesno, scale }

struct CheckInItem: Identifiable, Hashable {
    let id: String
    let packId: String
    let prompt: String
    let kind: CheckInResponseKind
}

struct CheckInPack: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let items: [CheckInItem]
}

/// First-party check-in packs (0004). Tap-based, no keyboard.
enum CheckInCatalog {
    static let all: [CheckInPack] = [
        CheckInPack(id: "body", title: "Body", symbol: "figure.stand", items: [
            .init(id: "body.pee", packId: "body", prompt: "Do you need to pee?", kind: .yesno),
            .init(id: "body.water", packId: "body", prompt: "When did you last drink water?", kind: .scale),
            .init(id: "body.posture", packId: "body", prompt: "How's your posture right now?", kind: .emoji),
        ]),
        CheckInPack(id: "hunger", title: "Hunger cues", symbol: "fork.knife", items: [
            .init(id: "hunger.now", packId: "hunger", prompt: "How hungry are you, honestly?", kind: .scale),
        ]),
        CheckInPack(id: "doomscroll", title: "Doomscroll cues", symbol: "iphone.gen3", items: [
            .init(id: "ds.now", packId: "doomscroll", prompt: "Are you doomscrolling right now?", kind: .yesno),
            .init(id: "ds.feel", packId: "doomscroll", prompt: "How's it feeling?", kind: .emoji),
        ]),
        CheckInPack(id: "mood", title: "Mood", symbol: "face.smiling", items: [
            .init(id: "mood.now", packId: "mood", prompt: "How are you feeling right now?", kind: .emoji),
        ]),
    ]

    static func item(id: String) -> CheckInItem? {
        all.flatMap(\.items).first { $0.id == id }
    }

    /// The shared mood-emoji palette (calm → low). Used by the `mood` check-in and,
    /// since 0024, by the reflection's optional feeling tap at close.
    static let moodEmojis = ["😌", "🙂", "😐", "😣", "😞"]
}

/// User-tunable check-in cadence + opt-ins (0004). Default OFF; pausable.
@MainActor
@Observable
final class CheckInSettings {
    static let shared = CheckInSettings()

    private let enabledKey = "checkin.enabled"
    private let cadenceKey = "checkin.cadence"
    private let pausedKey = "checkin.paused"
    private let packsKey = "checkin.packs"
    private let requireKey = "checkin.requireAnswer"

    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: enabledKey) } }
    var cadenceMinutes: Int { didSet { UserDefaults.standard.set(cadenceMinutes, forKey: cadenceKey) } }
    var paused: Bool { didSet { UserDefaults.standard.set(paused, forKey: pausedKey) } }
    var optedPackIds: Set<String> {
        didSet { UserDefaults.standard.set(Array(optedPackIds), forKey: packsKey) }
    }
    /// Opt-in self-imposed friction (0004): require an answer (hide the skip).
    /// Default OFF — the evidence favors frictionless skip.
    var requireAnswer: Bool { didSet { UserDefaults.standard.set(requireAnswer, forKey: requireKey) } }

    private init() {
        enabled = UserDefaults.standard.bool(forKey: enabledKey)
        cadenceMinutes = (UserDefaults.standard.object(forKey: cadenceKey) as? Int) ?? 30
        paused = UserDefaults.standard.bool(forKey: pausedKey)
        optedPackIds = Set(UserDefaults.standard.stringArray(forKey: packsKey) ?? ["doomscroll"])
        requireAnswer = UserDefaults.standard.bool(forKey: requireKey)
    }
}

/// Quiet hours so check-ins don't fire overnight (0004). Default 22:00–08:00.
enum QuietHours {
    static let startHour = 22
    static let endHour = 8

    static var isNow: Bool { isQuiet(Date()) }

    static func isQuiet(_ date: Date, calendar: Calendar = .current) -> Bool {
        let h = calendar.component(.hour, from: date)
        return h >= startHour || h < endHour
    }

    /// The next 08:00 at or after `date` — when a notification suppressed by
    /// quiet hours should land instead. The weekly review uses this (0050):
    /// the background pre-warm's natural window is overnight, and a review
    /// written at 3am should arrive at breakfast rather than buzz in the dark.
    static func end(after date: Date, calendar: Calendar = .current) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: date)
        comps.hour = endHour
        guard let today = calendar.date(from: comps) else { return date }
        if today > date { return today }
        return calendar.date(byAdding: .day, value: 1, to: today) ?? date
    }
}

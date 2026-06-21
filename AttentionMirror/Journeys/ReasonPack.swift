import Foundation

/// A portable, shareable set of reasons (0003's "Journey Pack", flattened to the
/// MVP's flat reason model). Structure + labels only — never personal logs.
struct PackReason: Codable, Hashable {
    let label: String
    let canonical: String
}

struct ReasonPack: Codable, Identifiable, Hashable {
    var schemaVersion: Int = 1
    var id: String
    var title: String
    var author: String?
    var reasons: [PackReason]
}

/// First-party curated packs (0003) — instant value, zero moderation.
enum FirstPartyPacks {
    static let all: [ReasonPack] = [
        ReasonPack(id: "doomscroll-detox", title: "Doomscroll detox", author: "Attention Mirror", reasons: [
            .init(label: "Bored", canonical: "bored"),
            .init(label: "Avoiding work", canonical: "avoidance"),
            .init(label: "FOMO", canonical: "anxious"),
            .init(label: "Just a habit", canonical: "habit"),
            .init(label: "Actually want to", canonical: "desire"),
        ]),
        ReasonPack(id: "winding-down", title: "Winding down", author: "Attention Mirror", reasons: [
            .init(label: "Tired", canonical: "tired"),
            .init(label: "Can't sleep", canonical: "tired"),
            .init(label: "Soothing myself", canonical: "anxious"),
            .init(label: "Lonely", canonical: "lonely"),
            .init(label: "Habit", canonical: "habit"),
        ]),
        ReasonPack(id: "focus", title: "Focus / ADHD", author: "Attention Mirror", reasons: [
            .init(label: "Avoiding a task", canonical: "avoidance"),
            .init(label: "Restless", canonical: "bored"),
            .init(label: "Need a dopamine hit", canonical: "bored"),
            .init(label: "Looking something up", canonical: "seeking"),
            .init(label: "Genuinely need it", canonical: "desire"),
        ]),
    ]
}

enum ReasonPackCoder {
    static func encode(_ pack: ReasonPack) -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(pack)
    }

    static func decode(_ data: Data) -> ReasonPack? {
        try? JSONDecoder().decode(ReasonPack.self, from: data)
    }

    static func decode(_ string: String) -> ReasonPack? {
        guard let data = string.data(using: .utf8) else { return nil }
        return decode(data)
    }
}

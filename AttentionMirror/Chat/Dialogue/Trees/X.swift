import Foundation

/// X-specific dialogue trees (0027) — the timeline is an anxiety amplifier, so the
/// bespoke tree leans on the felt-sense angle. Matched when `Target.appKey == "x"`.
/// Shows off the 0027 **body map** (locate the feeling) and **breath pacer** (a tiny
/// intervention before the doomscroll).
enum XTrees {

    static let all: [DialogueTree] = [anxious]

    static let anxious = Tree(id: "x.anxious.body",
                              app: "x", reason: "anxious", lens: .body) {
        Node("locate") {
            Say("Opening X while anxious — the timeline tends to feed it rather than settle it. First, where are you feeling it right now?")
            Module("body.map")                    // tap the region → a `body` signal
            Deepen("breathe")
        }
        Node("breathe") {
            Say("Before the timeline — want to take three slow breaths?")
            Module("breath.three")                // a mini urge-surfing pause
            Deepen("feed")
        }
        Node("feed") {
            Say("Now — will the timeline settle that, or just hand you more to feel it about?")
            Choice("More to feel", goTo: nil)
            Choice("Might settle it", goTo: nil)
        }
    }
}

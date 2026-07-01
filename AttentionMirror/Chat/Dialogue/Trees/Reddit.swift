import Foundation

/// Reddit-specific dialogue trees (0027) — the rabbit-hole engine (one answer, then
/// forty related threads). Matched when `Target.appKey == "reddit"`. The `bored` tree
/// opens with the 0027 **emotion wheel** to name the feeling underneath the pull.
enum RedditTrees {

    static let all: [DialogueTree] = [seeking, bored]

    // MARK: seeking — the one answer vs. the thread that eats an hour

    static let seeking = Tree(id: "reddit.seeking.timesink",
                              app: "reddit", reason: "seeking", lens: .timeSink) {
        Node("root") {
            Say("Reddit for a specific answer is a clear intention — the related threads are the trap. What's the one thing you're going in to find?")
            Choice("Got it in mind", goTo: "after")
            Choice("Just browsing", goTo: "browse")
            Deepen("after")
        }
        Node("after") {
            Say("Once you've got it — do you leave, or do the comments pull you down a thread?")
            Choice("Down a thread", goTo: nil)
            Choice("I leave", goTo: nil)
        }
        Node("browse") {
            Say("If it's browsing more than finding, is now the time — or would later be better?")
            Choice("Now's fine", goTo: nil)
            Choice("Later", goTo: nil)
        }
    }

    // MARK: bored — name the feeling first

    static let bored = Tree(id: "reddit.bored.timesink",
                            app: "reddit", reason: "bored", lens: .generic) {
        Node("name") {
            Say("Reddit for the boredom. Before you dive in — if you had to name the feeling underneath it, what is it?")
            Module("emotion.wheel")               // names a feeling + logs valence/arousal
            Deepen("under")
        }
        Node("under") {
            Say("Will an hour of threads actually meet that, or just bury it for a while?")
            Choice("Just bury it", goTo: nil)
            Choice("Might meet it", goTo: nil)
        }
    }
}

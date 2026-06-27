import Foundation

/// YouTube-specific dialogue trees (0024) — the next-video machine is engineered to
/// turn five minutes into fifty, so the bespoke trees lean on the **time-sink /
/// rabbit-hole** angle. Matched when `Target.appKey == "youtube"`.
enum YouTubeTrees {

    static let all: [DialogueTree] = [seeking, bored, habit]

    // MARK: seeking — the one video vs. autoplay

    static let seeking = Tree(id: "youtube.seeking.timeSink",
                              app: "youtube", reason: "seeking", lens: .timeSink) {
        Node("root") {
            Say("Opening YouTube to find something specific. What's the one video or answer you're after?")
            Choice("One thing", goTo: "after")
            Choice("Something to watch", goTo: "watch")
            Deepen("after")
        }
        Node("after") {
            Say("Autoplay and the sidebar are built to keep you past it. Want to grab the one thing and get out?")
            Choice("Yeah", goTo: nil)
            Choice("We'll see", goTo: nil)
        }
        Node("watch") {
            Say("If it's 'something to watch' more than a specific thing, is now the time for a rabbit hole?")
            Choice("Not really", goTo: nil)
            Choice("Sure", goTo: nil)
        }
    }

    // MARK: bored — the rabbit hole

    static let bored = Tree(id: "youtube.bored.timeSink",
                            app: "youtube", reason: "bored", lens: .timeSink) {
        Node("root") {
            Say("Bored, and reaching for YouTube. The next-video machine is very good at turning 5 minutes into 50. Want a quick lift, or to sink in for a while?",
                "YouTube for the boredom. Quick hit, or settling in for a stretch?")
            Choice("Quick lift", goTo: "quick")
            Choice("Sink in", goTo: "sink")
            Deepen("quick")
        }
        Node("quick") {
            Say("If you wanted to keep it to one video, what would help — picking it before you open, or a timer?")
            Choice("Pick it first", goTo: nil)
            Choice("A timer", goTo: nil)
        }
        Node("sink") {
            Say("Sinking in on purpose is allowed. Roughly when would you want to be done?")
            Choice("Soon-ish", goTo: nil)
            Choice("No idea", goTo: nil)
        }
    }

    // MARK: habit — filling the quiet

    static let habit = Tree(id: "youtube.habit.autopilot",
                            app: "youtube", reason: "habit", lens: .autopilot) {
        Node("root") {
            Say("YouTube on autopilot. Was there a video in mind, or did you just open it to fill the quiet?")
            Choice("Had one in mind", goTo: "one")
            Choice("Fill the quiet", goTo: "quiet")
            Deepen("quiet")
        }
        Node("one") {
            Say("Want to watch that and let the autoplay roll on to someone else?")
            Choice("Yeah", goTo: nil)
            Choice("We'll see", goTo: nil)
        }
        Node("quiet") {
            Say("What would the quiet feel like if you let it sit for ten seconds instead?")
            Choice("Uncomfortable", goTo: nil)
            Choice("Okay, actually", goTo: nil)
        }
    }
}

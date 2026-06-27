import Foundation

/// Instagram-specific dialogue trees (0024) — the feed's whole engine is social
/// comparison, so the bespoke trees lean into that where the generic per-reason
/// trees stay neutral. Matched when `Target.appKey == "instagram"`; the director
/// prefers these over the generic floor and rotates lenses across visits.
enum InstagramTrees {

    static let all: [DialogueTree] = [bored, habit, lonely]

    // MARK: bored — the comparison engine

    static let bored = Tree(id: "instagram.bored.comparison",
                            app: "instagram", reason: "bored", lens: .comparison) {
        Node("root") {
            Say("Bored, and reaching for Instagram. Bored *of* something, or just want the feed?",
                "Instagram for the boredom. Is there something behind it, or just the pull of the feed?")
            Choice("Of something", goTo: "ofWhat")
            Choice("Just the feed", goTo: "compare")
            Route(["everyone", "posts", "fomo", "missing", "their", "they"], goTo: "compare")
            Deepen("ofWhat")
        }
        Node("compare") {
            Say("Comparison is the feed's whole engine — it's built to make 'enough' feel far away. Will scrolling make that lighter, or louder?")
            Choice("Louder, probably", goTo: nil)
            Choice("Worth a look anyway", goTo: nil)
        }
        Node("ofWhat") {
            Say("What were you hoping a scroll would hand you — a spark, a rest, a distraction?")
            Choice("A spark", goTo: "compare")
            Choice("Not sure", goTo: "compare")
            Deepen("compare")
        }
    }

    // MARK: habit — checking for likes vs. pure thumb-reflex

    static let habit = Tree(id: "instagram.habit.autopilot",
                            app: "instagram", reason: "habit", lens: .autopilot) {
        Node("root") {
            Say("Instagram on autopilot. Honestly — are you checking for something (a like, a reply), or is your thumb just moving?")
            Choice("Checking something", goTo: "checking")
            Choice("Thumb just moving", goTo: "reflex")
            Deepen("reflex")
        }
        Node("checking") {
            Say("If there's nothing new waiting, does the pull go away — or would you scroll anyway?")
            Choice("Scroll anyway", goTo: nil)
            Choice("It'd go away", goTo: nil)
        }
        Node("reflex") {
            Say("What was the rest of you wanting when your hand reached for the icon?")
            Choice("A break", goTo: nil)
            Choice("To not feel bored", goTo: nil)
        }
    }

    // MARK: lonely — highlight reels vs. a real message

    static let lonely = Tree(id: "instagram.lonely.comparison",
                             app: "instagram", reason: "lonely", lens: .comparison) {
        Node("root") {
            Say("Lonely, and opening Instagram. Other people's highlight reels can deepen that as much as ease it. Hoping to feel closer to someone, or just less alone?")
            Choice("Closer to someone", goTo: "who")
            Choice("Less alone", goTo: "reel")
            Route(["everyone", "party", "fun", "without", "left out", "they"], goTo: "reel")
            Deepen("reel")
        }
        Node("who") {
            Say("Would a direct message to that one person do more than the feed would?")
            Choice("Probably", goTo: nil)
            Choice("Not sure", goTo: nil)
        }
        Node("reel") {
            Say("Highlight reels are everyone's best one percent. Will that make the lonely lighter, or heavier?")
            Choice("Heavier", goTo: nil)
            Choice("Lighter", goTo: nil)
        }
    }
}

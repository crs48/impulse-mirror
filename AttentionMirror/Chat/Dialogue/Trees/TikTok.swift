import Foundation

/// TikTok-specific dialogue trees (0024/0027) — the For You page is a pure time-sink
/// engine, so these lean on that. Matched when `Target.appKey == "tiktok"`. Shows off
/// the 0027 widgets: a `this-or-that` gut check and a `commitment dial` at the close.
enum TikTokTrees {

    static let all: [DialogueTree] = [bored, habit]

    // MARK: bored — wired-or-tired, then a soft stop

    static let bored = Tree(id: "tiktok.bored.timesink",
                            app: "tiktok", reason: "bored", lens: .timeSink) {
        Node("clock") {
            Say("TikTok when you're bored — it's engineered to be the easiest answer in the room. Quick gut check first:")
            Module("wired.tired")                 // this-or-that: 0 = Wired, 1 = Tired
            RouteValue(0.0...0.5, goTo: "wired")
            RouteValue(0.5...1.0, goTo: "tired")
            Deepen("spiral")
        }
        Node("wired") {
            Say("Wired and reaching for more input — the feed will happily keep you buzzing. Spend it somewhere real, or scroll it off?")
            Choice("Somewhere real", goTo: nil)
            Choice("Scroll it", goTo: "spiral")
            Deepen("spiral")
        }
        Node("tired") {
            Say("Tired — and the For You page can fake a second wind that costs you later. Rest, or a few more minutes?")
            Choice("Rest", goTo: nil)
            Choice("A few minutes", goTo: "spiral")
            Deepen("spiral")
        }
        Node("spiral") {
            Say("Honestly — is this a quick look, or the start of an hour?")
            Choice("Quick look", goTo: "sure")
            Choice("Could be an hour", goTo: nil)
            Deepen("sure")
        }
        Node("sure") {
            Say("How sure are you it'll stay quick?")
            Module("commit.sure")                 // commitment dial — logs how deliberate this feels
            Deepen("hold")
        }
        Node("hold") {
            Say("Whatever the number — maybe pick a soft stopping point before you go in.")
            Choice("I'll try", goTo: nil)
            Choice("Nah", goTo: nil)
        }
    }

    // MARK: habit — thumb-found-it-first

    static let habit = Tree(id: "tiktok.habit.autopilot",
                            app: "tiktok", reason: "habit", lens: .autopilot) {
        Node("root") {
            Say("TikTok on autopilot — your thumb found it before you decided. A trigger, or pure reflex?")
            Choice("Pure reflex", goTo: "reflex")
            Choice("Something set it off", goTo: "trigger")
            Deepen("want")
        }
        Node("reflex") {
            Say("What were you doing in the ten seconds before you reached for it?")
            Choice("Between things", goTo: "want")
            Choice("Nothing much", goTo: "want")
            Deepen("want")
        }
        Node("trigger") {
            Say("What was it — a lull, a feeling, a notification?")
            Choice("A lull", goTo: "want")
            Choice("A feeling", goTo: "want")
            Deepen("want")
        }
        Node("want") {
            Say("If your hand just moved on its own, what was the rest of you actually after?")
            Choice("A break", goTo: nil)
            Choice("Not sure", goTo: nil)
        }
    }
}

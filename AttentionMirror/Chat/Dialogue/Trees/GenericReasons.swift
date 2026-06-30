import Foundation

/// The **floor**: one branching dialogue tree per canonical reason (0024), applied
/// to any app that doesn't have a bespoke tree. Content migrates and deepens the old
/// linear `IntrospectionFlows` into real branches, grounded in 0017 (CBT
/// downward-arrow, motivational-interviewing reflections, urge-surfing / RAIN, and
/// WOOP-style "what would you rather" closes). Every reason resolves to *some* tree,
/// so no app is ever left without one; `other` is the ultimate fallback.
enum GenericReasonTrees {

    static let all: [DialogueTree] = [
        bored, anxious, lonely, avoidance, habit, tired,
        seeking, connect, desire, notification, breakTime, checking, other,
    ]

    // MARK: bored — restlessness (generic angle)

    static let bored = Tree(id: "generic.bored", reason: "bored", lens: .generic) {
        Node("root") {
            Say("Boredom is restless — it usually passes faster than it feels like it will. Bored *of* something, or just understimulated?",
                "Bored, huh. Of something in particular, or just restless and understimulated?",
                "Okay, bored. Is it boredom *with* something, or just a flat, restless kind?")
            Choice("Of something", goTo: "ofWhat")
            Choice("Just restless", goTo: "surf")
            Route(["everything", "life", "work", "school", "day"], goTo: "ofWhat")
            Deepen("hoped")
        }
        Node("ofWhat") {
            Say("What were you hoping a scroll would give you — a spark, a rest, a distraction?")
            Choice("A spark", goTo: nil)
            Choice("Honestly not sure", goTo: "hoped")
            Deepen("hoped")
        }
        Node("surf") {
            Say("Restlessness peaks and passes like a wave. If you couldn't touch your phone for 60 seconds of it, what would you do with them?")
            Choice("Sit with it", goTo: nil)
            Choice("No idea", goTo: "hoped")
            Deepen("hoped")
        }
        Node("hoped") {
            Say("If this exact feeling passed in a minute, would you still want to open it?")
            Choice("Probably not", goTo: nil)
            Choice("Yeah, I would", goTo: nil)
        }
    }

    // MARK: anxious — felt sense (body angle)

    static let anxious = Tree(id: "generic.anxious", reason: "anxious", lens: .body) {
        Node("root") {
            Say("Reaching for a screen when anxious is really common — naming it can take a little of its edge off. Where do you feel it, body or head?",
                "Anxious — okay. Naming it helps. Is it more in your body, or more in your head right now?")
            Choice("In my body", goTo: "body")
            Choice("More in my head", goTo: "head")
            Route(["work", "money", "deadline", "someone", "tomorrow", "health"], goTo: "specific")
            Deepen("settle")
        }
        Node("body") {
            Say("Where is it sitting right now — chest, stomach, shoulders?")
            Choice("Chest or stomach", goTo: "settle")
            Choice("Everywhere", goTo: "settle")
            Deepen("settle")
        }
        Node("head") {
            Say("Is the worry about something specific, or more of a background hum?")
            Choice("Something specific", goTo: "specific")
            Choice("Background hum", goTo: "settle")
            Deepen("settle")
        }
        Node("specific") {
            Say("Will this app actually settle that — or just pause it for a few minutes?")
            Choice("Just pause it", goTo: nil)
            Choice("Might help", goTo: nil)
        }
        Node("settle") {
            Say("Will scrolling settle the anxiety, or just point your attention somewhere else for a bit?")
            Choice("Point it elsewhere", goTo: nil)
            Choice("Not sure", goTo: nil)
        }
    }

    // MARK: lonely — reaching for people (connection angle)

    static let lonely = Tree(id: "generic.lonely", reason: "lonely", lens: .connection) {
        Node("root") {
            Say("Wanting connection is human. Is there a specific person you're hoping to feel closer to?",
                "Lonely is worth a beat. Someone specific on your mind, or more of a general lonely?")
            Choice("Someone specific", goTo: "who")
            Choice("Just lonely", goTo: "shape")
            Route(["miss", "friend", "family", "ex", "partner", "them"], goTo: "who")
            Deepen("shape")
        }
        Node("who") {
            Say("Would messaging that one real person beat the feed right now — even a short hello?")
            Choice("Maybe", goTo: nil)
            Choice("Not really", goTo: nil)
        }
        Node("shape") {
            Say("Would a scroll give you connection, or just the shape of it?")
            Choice("The shape of it", goTo: nil)
            Choice("Real enough", goTo: nil)
        }
    }

    // MARK: avoidance — what you're stepping away from (values angle)

    static let avoidance = Tree(id: "generic.avoidance", reason: "avoidance", lens: .values) {
        Node("root") {
            Say("Sounds like there's something you're stepping away from. Want to name it, or just notice it for now?")
            Choice("Name it", goTo: "what")
            Choice("Just notice", goTo: "notice")
            Route(["work", "email", "study", "chore", "call", "task"], goTo: "what")
            Deepen("trade")
        }
        Node("what") {
            Say("What makes it feel hard to face right now?")
            Choice("It's a lot", goTo: "trade")
            Choice("Not sure", goTo: "trade")
            Deepen("trade")
        }
        Node("notice") {
            Say("Okay to just notice it without fixing it this second. Knowing that, do you still want to open the app?")
            Choice("Yeah", goTo: nil)
            Choice("Maybe not", goTo: nil)
        }
        Node("trade") {
            Say("How would two honest minutes on the real thing feel, compared to opening this?")
            Choice("Harder but better", goTo: nil)
            Choice("About the same", goTo: nil)
        }
    }

    // MARK: habit — autopilot (habit angle)

    static let habit = Tree(id: "generic.habit", reason: "habit", lens: .autopilot) {
        Node("root") {
            Say("Autopilot is the strongest pull of all — and you just interrupted it, which is the hard part. Did anything prompt this, or was it pure reflex?",
                "Habit, huh — and you caught it mid-reach. Was there a trigger, or did your hand just move?")
            Choice("Pure reflex", goTo: "reflex")
            Choice("Something did", goTo: "prompt")
            Deepen("want")
        }
        Node("reflex") {
            Say("What were you doing in the ten seconds before you reached for it?")
            Choice("Nothing much", goTo: "want")
            Choice("Between things", goTo: "want")
            Deepen("want")
        }
        Node("prompt") {
            Say("What was the prompt — a notification, a lull, a feeling?")
            Choice("A lull", goTo: "want")
            Choice("A feeling", goTo: "want")
            Deepen("want")
        }
        Node("want") {
            Say("If your hand just moved on its own — what was the rest of you actually wanting?")
            Choice("A break", goTo: nil)
            Choice("Not sure", goTo: nil)
        }
    }

    // MARK: tired — winding down (body angle)

    static let tired = Tree(id: "generic.tired", reason: "tired", lens: .body) {
        // 0025 — opens with an interactive **energy probe** that branches the tree on
        // the captured value (the value-route demonstration).
        Node("energyCheck") {
            Say("Winding down makes sense — a scroll can quietly wake the brain back up, though. First, a quick read:")
            Module("energy.batt")
            RouteValue(0.0...0.4, goTo: "lowEnergy")
            RouteValue(0.4...1.0, goTo: "okEnergy")
            Deepen("okEnergy")
        }
        Node("lowEnergy") {
            Say("Running low — and a feed can fake a second wind that costs you later. Rest, or a gentle wind-down?")
            Choice("Rest", goTo: "rest")
            Choice("Wind-down", goTo: "wind")
            Deepen("wind")
        }
        Node("okEnergy") {
            Say("Something left in the tank. Is this the screen you want, or just the nearest one?")
            Choice("The one I want", goTo: nil)
            Choice("Nearest one", goTo: "screen")
            Deepen("wind")
        }
        Node("rest") {
            Say("What would actually help your body wind down right now?")
            Choice("Not the phone", goTo: nil)
            Choice("Not sure", goTo: nil)
        }
        Node("screen") {
            Say("Restlessness peaks and passes like a wave. Could you ride 30 seconds of it instead?")
            Choice("I'll try", goTo: nil)
            Choice("Probably not", goTo: nil)
        }
        Node("wind") {
            Say("Honestly — will this app wind you down, or wind you up?")
            Choice("Up, probably", goTo: nil)
            Choice("Down", goTo: nil)
        }
    }

    // MARK: seeking — looking something up (time-sink angle)

    static let seeking = Tree(id: "generic.seeking", reason: "seeking", lens: .timeSink) {
        Node("root") {
            Say("Looking something specific up is a clear intention — easy to get pulled past it, so keep it in mind. What's the one thing you're going in to find?")
            Choice("Got it in mind", goTo: "after")
            Choice("Just browsing", goTo: "browse")
            Deepen("after")
        }
        Node("after") {
            Say("Once you've got it, what usually happens — do you leave, or keep going?")
            Choice("Keep going", goTo: nil)
            Choice("I leave", goTo: nil)
        }
        Node("browse") {
            Say("If it's browsing more than finding, is now the time — or would later be better?")
            Choice("Now's fine", goTo: nil)
            Choice("Later", goTo: nil)
        }
    }

    // MARK: connect — reaching out (connection angle)

    static let connect = Tree(id: "generic.connect", reason: "connect", lens: .connection) {
        Node("root") {
            Say("Reaching out to someone is a good reason. Is it one person, or the feed in general?")
            Choice("One person", goTo: "one")
            Choice("The feed", goTo: "feed")
            Deepen("one")
        }
        Node("one") {
            Say("See if you can keep it to that — message them, then put it down?")
            Choice("I can try", goTo: nil)
            Choice("We'll see", goTo: nil)
        }
        Node("feed") {
            Say("Would the feed actually connect you, or just look like it?")
            Choice("Just look like it", goTo: nil)
            Choice("Real enough", goTo: nil)
        }
    }

    // MARK: desire — genuinely want to (values angle)

    static let desire = Tree(id: "generic.desire", reason: "desire", lens: .values) {
        Node("root") {
            Say("Genuinely wanting it is a fine reason — going in on purpose tends to feel better than on autopilot. What do you want to do once you're in?")
            Choice("Something specific", goTo: "plan")
            Choice("Just enjoy it", goTo: "enjoy")
            Deepen("plan")
        }
        Node("plan") {
            Say("Want to hold that one thing in mind so the feed doesn't swallow it?")
            Choice("Yeah", goTo: nil)
            Choice("It's fine", goTo: nil)
        }
        Node("enjoy") {
            Say("Fair — choosing it on purpose is the whole point. Set a soft stopping point first?")
            Choice("Sure", goTo: nil)
            Choice("Nah", goTo: nil)
        }
    }

    // MARK: notification — a ping pulled you (generic angle)

    static let notification = Tree(id: "generic.notification", reason: "notification", lens: .generic) {
        Node("root") {
            Say("A notification did its job and pulled you in. Do you know what it was, or is it the pull you're chasing?")
            Choice("I know what it was", goTo: "urgent")
            Choice("Chasing the pull", goTo: "pull")
            Deepen("urgent")
        }
        Node("urgent") {
            Say("If it turned out to be nothing urgent, would you still want to open the app?")
            Choice("Probably not", goTo: nil)
            Choice("Yeah", goTo: nil)
        }
        Node("pull") {
            Say("Could it wait an hour — or does it genuinely need you right now?")
            Choice("It could wait", goTo: nil)
            Choice("Needs me now", goTo: nil)
        }
    }

    // MARK: break — taking a break (generic angle)

    static let breakTime = Tree(id: "generic.break", reason: "break", lens: .generic) {
        Node("root") {
            Say("A real break can be restorative — the trick is choosing it rather than defaulting to it. Is this the break you want, or the easiest one to reach for?")
            Choice("The one I want", goTo: "want")
            Choice("The easiest", goTo: "easy")
            Deepen("want")
        }
        Node("want") {
            Say("What would make this feel like a real break when you look back on it?")
            Choice("Knowing when to stop", goTo: nil)
            Choice("Not sure", goTo: nil)
        }
        Node("easy") {
            Say("If you had ten free minutes and no phone, what would you actually want to do?")
            Choice("Something else", goTo: nil)
            Choice("Honestly, this", goTo: nil)
        }
    }

    // MARK: checking — a quick check (time-sink angle)

    static let checking = Tree(id: "generic.checking", reason: "checking", lens: .timeSink) {
        Node("root") {
            Say("A quick check can be exactly that, or the start of a long scroll. Which is this — a check, or a scroll?")
            Choice("Just a check", goTo: "check")
            Choice("Could go long", goTo: "long")
            Deepen("check")
        }
        Node("check") {
            Say("Want to keep it to the one thing and put it down after?")
            Choice("Yeah", goTo: nil)
            Choice("We'll see", goTo: nil)
        }
        Node("long") {
            Say("If it tends to go long, is now a good time for that?")
            Choice("Not really", goTo: nil)
            Choice("It's fine", goTo: nil)
        }
    }

    // MARK: other — the ultimate fallback (any unmatched reason)

    static let other = Tree(id: "generic.other", reason: "other", lens: .generic) {
        Node("root") {
            Say("Thanks for naming it — noticing the why is the whole point, no judgment either way. If this feeling passed in a minute, would you still want to open it?")
            Choice("Probably not", goTo: "pass")
            Choice("Yeah, I would", goTo: "want")
            Deepen("pass")
        }
        Node("pass") {
            Say("What were you hoping you'd feel after a little while on it?")
            Choice("Better", goTo: nil)
            Choice("Not sure", goTo: nil)
        }
        Node("want") {
            Say("Fair enough — going in on purpose beats autopilot. Anything you want to keep in mind while you're there?")
            Choice("Yeah", goTo: nil)
            Choice("Nope", goTo: nil)
        }
    }
}

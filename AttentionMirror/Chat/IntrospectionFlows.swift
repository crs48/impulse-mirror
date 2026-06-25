import Foundation

/// The scripted introspection content (0020) — the floor that runs when Apple
/// Intelligence isn't available. Per canonical reason: a short acknowledging
/// **reflection**, then a sequence of **deepening questions** that walk from the
/// surface toward the root (CBT Socratic / "downward arrow"), in the spirit of
/// motivational interviewing (non-judgmental, autonomy-supportive — 0017). The
/// `tired`/restless flows nod to urge-surfing; several end on a WOOP-style
/// "what would you rather" / implementation-intention beat.
enum IntrospectionFlows {

    /// The first reflection, shown right after the reason is named.
    static func reflection(_ key: String) -> String { reflections[key] ?? defaultReflection }

    /// The ordered deepening questions for a reason (the "Go deeper" sequence).
    static func deepenings(_ key: String) -> [String] { deepenings[key] ?? defaultDeepenings }

    /// A short reflective acknowledgement to prefix a deepening question *after the
    /// user actually answered* (not when they just tapped "Go deeper"). Rotated by
    /// step so it doesn't read identically each time.
    static func ack(step: Int) -> String {
        acks[(step - 1) % acks.count]
    }

    private static let acks = ["Mm.", "Worth sitting with.", "Okay — noticing that.", "Fair."]

    private static let defaultReflection =
        "Thanks for naming it — noticing the why is the whole point. No judgment either way."

    private static let defaultDeepenings = [
        "If this feeling passed in a minute, would you still want to open it?",
        "What were you hoping you'd feel after a little while on it?",
        "What would actually feel good right now — even for 60 seconds?",
    ]

    private static let reflections: [String: String] = [
        "bored":        "Boredom is restless — it usually passes faster than it feels like it will.",
        "anxious":      "Reaching for a screen when anxious is really common. Naming it can take a little of its edge off.",
        "lonely":       "Wanting connection is human. Worth a beat to ask whether this app will actually give you that right now.",
        "avoidance":    "Sounds like there's something you're stepping away from. Okay to just notice that, without fixing it this second.",
        "habit":        "Autopilot is the strongest pull of all — and you just interrupted it, which is the hard part.",
        "tired":        "Winding down makes sense. A scroll can quietly wake the brain back up, though.",
        "seeking":      "Looking something specific up is a clear intention — easy to get pulled past it, so keep it in mind.",
        "connect":      "Reaching out to someone is a good reason. See if you can keep it to that.",
        "desire":       "Genuinely wanting it is a fine reason. Going in on purpose tends to feel better than on autopilot.",
        "notification": "A notification did its job and pulled you in. Does it still matter now that you're here?",
        "break":        "A real break can be restorative — the trick is choosing it rather than defaulting to it.",
        "checking":     "A quick check can be exactly that, or the start of a long scroll. Your call.",
    ]

    private static let deepenings: [String: [String]] = [
        "bored": [
            "Bored *of* something in particular, or just restless and understimulated?",
            "What were you hoping a scroll would give you — a spark, a rest, a distraction?",
            "If you had 60 seconds of feeling exactly like this and couldn't touch your phone, what would you do with them?",
        ],
        "anxious": [
            "Where do you feel the anxiety in your body right now?",
            "Is the worry about something specific, or more of a background hum?",
            "Will this app actually settle that — or just pause it for a few minutes?",
        ],
        "lonely": [
            "Is there a specific person you're hoping to feel closer to?",
            "Would a scroll give you connection, or just the shape of it?",
            "Would messaging one real person beat the feed right now — even a short hello?",
        ],
        "avoidance": [
            "What's the thing you'd be stepping away from by opening this?",
            "What makes it feel hard to face right now?",
            "How would two honest minutes on it feel, compared to opening this?",
        ],
        "habit": [
            "Did anything actually prompt this, or was it pure reflex?",
            "What were you doing in the ten seconds before you reached for it?",
            "If your hand just moved on its own — what was the rest of you actually wanting?",
        ],
        "tired": [
            "Is it rest you're after, or just a screen to point your eyes at?",
            "Restlessness peaks and passes like a wave if you let it. Could you ride 30 seconds of it?",
            "What would actually help your body wind down right now?",
        ],
        "seeking": [
            "What's the one thing you're going in to find?",
            "Once you've got it, what usually happens — do you leave, or keep going?",
            "Want to hold that one thing in mind so the feed doesn't swallow it?",
        ],
        "notification": [
            "Do you know what the notification was, or is it the pull you're chasing?",
            "If it turned out to be nothing urgent, would you still want to open the app?",
            "Could it wait an hour — or does it genuinely need you now?",
        ],
    ]
}

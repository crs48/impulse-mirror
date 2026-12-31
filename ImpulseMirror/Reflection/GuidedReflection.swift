import Foundation

/// The guided reflection (0071): a short fixed script of button-answered
/// questions whose answers flatten into one first-person sentence, which the
/// drawer types into the intercept's ordinary draft field.
///
/// This file is deliberately pure — no SwiftUI, no SwiftData, no side effects
/// — because the flattening is the only part of the feature with any logic in
/// it and it should be testable without standing up a view. Everything the
/// drawer does beyond this is presentation.
///
/// It is **not** a dialogue engine. 0024 designed a branching per-app tree
/// with a DSL, a director, and a keyword router, and every line of it was
/// deleted in the 0045 purge. There are a few fixed scripts here — `standard`
/// for the intercept, `fromNotification` (0094) for its question tapped on a
/// notification, both again for a mirror that is no app, and `afterClosing`
/// (0087) for the session question — and choosing between them is the
/// caller's one-line decision (`QuickReflectionView` picks by how it was
/// opened). Still values, still no engine.

/// One answer chip.
///
/// Two strings, always. `label` is what the chip says; `clause` is what the
/// sentence says. They are different registers on purpose: the chip has to be
/// scannable at arm's length ("Killing time") and the clause has to sound like
/// a person wrote it ("Right now I am killing time."). One field for both is
/// how you end up with "Right now I am A specific task."
///
/// A nil `clause` contributes nothing to the sentence. Today that is only
/// "Something else", which honestly means "none of these" — and "none of
/// these" is information, so the option stays and the sentence simply runs
/// one clause shorter.
struct GuidedOption: Equatable, Sendable {
    let label: String
    let clause: String?
}

/// One question and its chips.
///
/// `prompt` and `clause` both carry `GuidedScript.appToken` where the app's
/// name goes, rather than being built with string interpolation at call time.
/// That keeps the whole script a compile-time constant a test can walk.
struct GuidedQuestion: Equatable, Sendable {
    let prompt: String
    let options: [GuidedOption]
}

enum GuidedScript {

    /// Stands in for the app's name. The object-replacement character rather
    /// than "%@" or "{app}": it cannot collide with anything a clause might
    /// legitimately contain, and it is visibly wrong if it ever leaks into a
    /// journal entry instead of being substituted.
    static let appToken = "\u{FFFC}"

    /// The intercept's script. Three questions, in this order, for every app.
    ///
    /// Copy rules that constrain what can go here, all of them load-bearing
    /// rather than stylistic:
    ///
    /// - **No em dashes** (the standing owner rule, and `ReviewLint.emDash`).
    /// - **Nothing from `ReviewLint.bannedPhrases` or `shameVocabulary`.** A
    ///   composed sentence lands in `Reach.reflection` like any other, so it
    ///   reaches the weekly digest and can be picked as a quote. A clause
    ///   carrying "progress" or "wasted" would be the app failing its own
    ///   lint with words the app wrote.
    /// - **No `" | "` and no newlines.** `RealWeekDigest.logRow` renders the
    ///   reach log as a markdown table split on that exact separator and
    ///   `WeeklyDigest.loggedAnswers` splits it back; a clause carrying one
    ///   would corrupt the parse a week later in a file nobody is watching.
    /// - **Short.** The drawer is as high as the longest question makes it
    ///   (0094) and the field above it is not scrolled during the flow, so a
    ///   long clause pushes the sentence out of view at large Dynamic Type
    ///   sizes.
    ///
    /// `GuidedReflectionTests` pins all four rather than trusting this
    /// comment.
    ///
    /// The tense is deliberate and looks wrong at a glance: the question is
    /// present ("Are you opening…"), the clause is past ("I opened…"). The
    /// question is asked in the moment the intercept fires, before the app is
    /// open; the clause is read later, in the journal, when they did.
    static let standard: [GuidedQuestion] = [
        purpose("Are you opening", "opened"),
        reason("Where are you up to right now?"),
        feeling,
    ]

    /// The same for a mirror somebody named themself (`Target.isCustom`): a
    /// console, a book or the TV is reached for, not opened (0094).
    static let standardCustom: [GuidedQuestion] = [
        purpose("Are you reaching for", "reached for"),
        reason("Where are you up to right now?"),
        feeling,
    ]

    /// For whoever tapped the question on its notification (0094). It asks
    /// that very question first, and then in the past tense: by the time the
    /// notification is tapped, the app is open.
    static let fromNotification: [GuidedQuestion] = [
        reason(QuickReflectionCopy.prompt(app: appToken)),
        purpose("Did you open", "opened"),
        feeling,
    ]

    static let fromNotificationCustom: [GuidedQuestion] = [
        reason(QuickReflectionCopy.prompt(app: appToken)),
        purpose("Did you reach for", "reached for"),
        feeling,
    ]

    // MARK: The questions they share
    //
    // Each is written once (0094). How one is asked may change with the moment;
    // its answers may not, so that a reason counts as the same reason wherever
    // it was given.

    private static func purpose(_ ask: String, _ did: String) -> GuidedQuestion {
        GuidedQuestion(prompt: "\(ask) \(appToken) on purpose?", options: [
            GuidedOption(label: "Yes", clause: "I \(did) \(appToken) on purpose."),
            GuidedOption(label: "No", clause: "I \(did) \(appToken) without meaning to."),
        ])
    }

    private static func reason(_ ask: String) -> GuidedQuestion {
        GuidedQuestion(prompt: ask, options: [
            GuidedOption(label: "Research", clause: "Right now I am looking something up."),
            GuidedOption(label: "A specific task", clause: "Right now I am in the middle of something."),
            GuidedOption(label: "Relaxing", clause: "Right now I am chilling."),
            GuidedOption(label: "Killing time", clause: "Right now I am killing time."),
            GuidedOption(label: "Something else", clause: nil),
        ])
    }

    private static let feeling = GuidedQuestion(prompt: "How do you feel about this reach?", options: [
        GuidedOption(label: "Good", clause: "I feel good about this reach."),
        GuidedOption(label: "Bad", clause: "I feel bad about this reach."),
        GuidedOption(label: "Neutral", clause: "I don't feel much either way about it."),
    ])

    /// The session script (0087) — the second value 0071's header predicted.
    /// Asked *after* the app closed, from the close notification's tap-through,
    /// so the tense split above collapses: the session is over, and both the
    /// questions and the clauses are past tense. Same copy rules, same lints,
    /// same three-beat shape as `standard`.
    static let afterClosing: [GuidedQuestion] = [
        // Three beats (Ananta, device passes): the conscious check, the
        // session's texture, the exit state. The middle chips each answer
        // "what kind of session" grammatically — the earlier
        // hooked/nothing-hooked pair did not and was cut for it. "An endless
        // scroll" says the doomscroll thing without the word, which
        // `ReviewLint.shameVocabulary` bans outright.
        GuidedQuestion(prompt: "Did you check \(appToken) consciously?", options: [
            GuidedOption(label: "Yes", clause: "I checked \(appToken) consciously."),
            GuidedOption(label: "No", clause: "I checked \(appToken) unconsciously."),
        ]),
        GuidedQuestion(prompt: "What kind of session was that?", options: [
            GuidedOption(label: "Endless scroll", clause: "It was an endless scroll."),
            GuidedOption(label: "A useful one", clause: "It was actually useful."),
            GuidedOption(label: "A rabbit hole", clause: "I got pulled down a rabbit hole."),
            GuidedOption(label: "Toes in the sand", clause: "I was just kicking my toes in the sand."),
        ]),
        GuidedQuestion(prompt: "How are you leaving?", options: [
            GuidedOption(label: "Uplifted", clause: "I'm leaving uplifted."),
            GuidedOption(label: "Wired", clause: "I'm leaving wired."),
            GuidedOption(label: "Anxious", clause: "I'm leaving anxious."),
            GuidedOption(label: "About the same", clause: "I'm leaving about the same as I came."),
        ]),
    ]

    /// The one a screen asks from.
    static func script(for mode: ReflectionMode, tapped: Bool, isCustom: Bool) -> [GuidedQuestion] {
        if mode == .afterClosing { return afterClosing }
        if tapped { return isCustom ? fromNotificationCustom : fromNotification }
        return isCustom ? standardCustom : standard
    }
}

/// Where the user is in the script, and what they have chosen so far.
///
/// Held in `@State` on the intercept and thrown away with the screen. It is a
/// form, not a latch: nothing here is persisted, and nothing here should be
/// (0065 — a per-device record of "did X happen" is the shape that breaks
/// once devices sync; this is neither).
struct GuidedAnswers: Equatable, Sendable {
    /// The question on screen. Equals `chosen.count` once the last one is
    /// answered, which is what `isComplete` reads.
    private(set) var step = 0
    /// One optional option index per question, so an abandoned flow still
    /// says whatever it managed to say.
    private(set) var chosen: [Int?]

    let script: [GuidedQuestion]

    init(script: [GuidedQuestion] = GuidedScript.standard) {
        self.script = script
        self.chosen = Array(repeating: nil, count: script.count)
    }

    var isComplete: Bool { step >= script.count }
    var canGoBack: Bool { step > 0 }
    /// The question to render, or nil when the script is finished.
    var current: GuidedQuestion? { isComplete ? nil : script[step] }

    /// Record an answer and advance. Out-of-range indices are ignored rather
    /// than trapped: the chips are built from `current`, so this can only
    /// happen if the two ever drift, and a dropped tap beats a crash on the
    /// one screen the user did not choose to be on.
    mutating func choose(_ option: Int) {
        guard let question = current, question.options.indices.contains(option) else { return }
        chosen[step] = option
        step += 1
    }

    /// Backspace. Steps back one question **and forgets the answer that was
    /// given there**, because the sentence in the field behind the drawer is
    /// rebuilt from `chosen` on every change — leaving the old answer in place
    /// would put a clause back on screen that the user just withdrew.
    mutating func back() {
        guard canGoBack else { return }
        step -= 1
        chosen[step] = nil
    }

    /// The whole point: the chosen clauses, in question order, joined by a
    /// space, with the app's name substituted in.
    ///
    /// `nil` when nothing has been chosen (or when every choice so far was a
    /// clause-less one), so an abandoned flow writes no reflection rather than
    /// an empty string. That distinction is real: `JournalsListView` and
    /// `MirrorView.recentWords` both filter on `!= "" `, and a reach holding
    /// `""` would be an entry in neither while still looking like one in the
    /// store. (`ReflectionsExport` stopped filtering in 0093 — it exports
    /// wordless reaches deliberately — but it trims before deciding, so a
    /// `""` reach still exports as a null `reflection`, never as words.)
    func sentence(appName: String) -> String? {
        let clauses = zip(script, chosen).compactMap { question, index -> String? in
            guard let index, question.options.indices.contains(index) else { return nil }
            return question.options[index].clause?
                .replacingOccurrences(of: GuidedScript.appToken, with: appName)
        }
        return clauses.isEmpty ? nil : clauses.joined(separator: " ")
    }
}

extension GuidedQuestion {
    /// The prompt with the app's name substituted in.
    func promptText(appName: String) -> String {
        prompt.replacingOccurrences(of: GuidedScript.appToken, with: appName)
    }
}

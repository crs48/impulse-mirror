import XCTest
@testable import ImpulseMirror

/// The guided reflection's flattening (0071).
///
/// Worth its own suite because this is the only logic in the feature — the
/// drawer is presentation and the save path is unchanged — and because the
/// sentences it composes land in `Reach.reflection` like any other, which
/// means they travel to the weekly digest, get rendered into a markdown table,
/// get parsed back out of it, and get linted. Four separate ways for a badly
/// chosen clause to break something a week later, in a file nobody is
/// watching. So the script's copy rules are asserted here rather than trusted
/// to the doc comment that states them.
final class GuidedReflectionTests: XCTestCase {

    private let app = "Twitter"

    /// Every script there is. Every copy-rule test below walks this list, so
    /// one more joins the lints by joining it, and `testWhichScriptAScreenAsks`
    /// knows a script that has not.
    private let scripts: [(name: String, script: [GuidedQuestion])] = [
        ("standard", GuidedScript.standard),
        ("standardCustom", GuidedScript.standardCustom),
        ("fromNotification", GuidedScript.fromNotification),
        ("fromNotificationCustom", GuidedScript.fromNotificationCustom),
        ("afterClosing", GuidedScript.afterClosing),
    ]

    // MARK: - The sentence

    func testTheThreeAnswersFlattenIntoOneSentence() {
        var answers = GuidedAnswers()
        answers.choose(1)   // No
        answers.choose(3)   // Killing time
        answers.choose(1)   // Bad
        XCTAssertEqual(answers.sentence(appName: app),
                       "I opened Twitter without meaning to. "
                       + "Right now I am killing time. I feel bad about this reach.")
    }

    /// Every reachable combination of every script, not a sampled few: the
    /// scripts are small enough to walk exhaustively (an odometer over the
    /// option counts, so a script of any length joins the walk), and the
    /// thing this is really guarding is that no pairing of clauses produces
    /// a sentence that trips the checks further down this file.
    ///
    /// And after every answer of it, because they can leave after any of them
    /// and that is then what is kept.
    func testEveryCombinationComposesCleanly() {
        for (name, script) in scripts {
            var picks = Array(repeating: 0, count: script.count)
            while true {
                var answers = GuidedAnswers(script: script)
                let context = "\(name) \(picks.map(String.init).joined(separator: "/"))"
                for (question, pick) in zip(script, picks) {
                    let before = answers.sentence(appName: app)
                    answers.choose(pick)
                    let clause = question.options[pick].clause?
                        .replacingOccurrences(of: GuidedScript.appToken, with: app)
                    let said = [before, clause].compactMap { $0 }.joined(separator: " ")
                    XCTAssertEqual(answers.sentence(appName: app) ?? "", said, context)
                }
                let sentence = answers.sentence(appName: app)
                XCTAssertNotNil(sentence, context)
                if let sentence {
                    XCTAssertFalse(sentence.contains(GuidedScript.appToken),
                                   "the app-name token must never survive into the words")
                    XCTAssertTrue(sentence.contains(app),
                                  "one clause always names the app (\(context))")
                    assertLintClean(sentence, context: context)
                }
                // Advance the odometer; done when it wraps.
                var digit = script.count - 1
                while digit >= 0 {
                    picks[digit] += 1
                    if picks[digit] < script[digit].options.count { break }
                    picks[digit] = 0
                    digit -= 1
                }
                if digit < 0 { break }
            }
        }
    }

    /// Answers given from the notification read in the order they were given
    /// (0094), and what somebody named themself was reached for, not opened.
    func testTheNotificationsAnswersFlattenIntoOneSentence() {
        for (script, purpose) in [
            (GuidedScript.fromNotification, "I opened Twitter without meaning to."),
            (GuidedScript.fromNotificationCustom, "I reached for Twitter without meaning to."),
        ] {
            var answers = GuidedAnswers(script: script)
            answers.choose(3)   // Killing time
            XCTAssertEqual(answers.sentence(appName: app), "Right now I am killing time.")
            answers.choose(1)   // No
            answers.choose(1)   // Bad
            XCTAssertEqual(answers.sentence(appName: app),
                           "Right now I am killing time. \(purpose) I feel bad about this reach.")
        }
    }

    /// The session script's golden (0087) — the flattened sentence the spec
    /// promises, pinned the way the intercept script's is above.
    func testTheSessionScriptFlattensIntoOneSentence() {
        var answers = GuidedAnswers(script: GuidedScript.afterClosing)
        answers.choose(1)   // No
        answers.choose(0)   // An endless scroll
        answers.choose(2)   // Anxious
        XCTAssertEqual(answers.sentence(appName: "Instagram"),
                       "I checked Instagram unconsciously. It was an endless scroll. "
                       + "I'm leaving anxious.")
    }

    /// Nil, not "". `JournalsListView` and `MirrorView.recentWords` filter
    /// reflections on `!= ""`, so a reach holding an empty string would be an
    /// entry in neither of them while still looking like one in the store.
    /// (`ReflectionsExport` stopped filtering in 0093 — it exports wordless
    /// reaches on purpose — but it trims before asking, so an empty string
    /// still exports as a null `reflection`, not as words.)
    func testAnUnansweredFlowIsNilRatherThanEmpty() {
        XCTAssertNil(GuidedAnswers().sentence(appName: app))
    }

    func testAPartialFlowKeepsWhatItHas() {
        var answers = GuidedAnswers()
        answers.choose(0)   // Yes, and nothing else
        XCTAssertEqual(answers.sentence(appName: app), "I opened Twitter on purpose.")
    }

    /// The clause-less option is a real answer meaning "none of these". The
    /// sentence simply runs one clause shorter rather than saying something
    /// the user did not choose.
    func testSomethingElseContributesNoClause() {
        let somethingElse = GuidedScript.standard[1].options.count - 1
        XCTAssertNil(GuidedScript.standard[1].options[somethingElse].clause,
                     "the last option of question two is the clause-less one")

        var answers = GuidedAnswers()
        answers.choose(0)             // Yes
        answers.choose(somethingElse)
        answers.choose(0)             // Good
        XCTAssertEqual(answers.sentence(appName: app),
                       "I opened Twitter on purpose. I feel good about this reach.")
    }

    /// The chips are built from `current`, so an out-of-range index means the
    /// two have drifted. A dropped tap beats a crash on the one screen the
    /// user did not choose to be on.
    func testAnOutOfRangeTapIsIgnoredRatherThanFatal() {
        var answers = GuidedAnswers()
        answers.choose(GuidedScript.standard[0].options.count)
        XCTAssertNil(answers.sentence(appName: app))
        XCTAssertEqual(answers.step, 0, "an out-of-range tap must not advance the script")
    }

    // MARK: - Back is backspace

    func testBackDropsExactlyTheLastClause() {
        var answers = GuidedAnswers()
        answers.choose(1)   // No
        answers.choose(3)   // Killing time
        XCTAssertEqual(answers.sentence(appName: app),
                       "I opened Twitter without meaning to. Right now I am killing time.")

        answers.back()
        XCTAssertEqual(answers.sentence(appName: app), "I opened Twitter without meaning to.",
                       "the withdrawn answer must leave the sentence with it")
        XCTAssertEqual(answers.step, 1)

        answers.back()
        XCTAssertNil(answers.sentence(appName: app))
        XCTAssertFalse(answers.canGoBack, "the first question is the floor")
    }

    /// Back then a different answer replaces the clause rather than adding a
    /// second one. The draft is rebuilt from `chosen` on every change, so a
    /// stale entry here would put a withdrawn clause back on screen.
    func testChangingAnAnswerReplacesItsClause() {
        var answers = GuidedAnswers()
        answers.choose(0)   // Yes
        answers.back()
        answers.choose(1)   // No
        XCTAssertEqual(answers.sentence(appName: app), "I opened Twitter without meaning to.")
    }

    func testCompletionIsTheLastAnswer() {
        var answers = GuidedAnswers()
        XCTAssertFalse(answers.isComplete)
        answers.choose(0)
        answers.choose(0)
        XCTAssertFalse(answers.isComplete)
        XCTAssertNotNil(answers.current)
        answers.choose(0)
        XCTAssertTrue(answers.isComplete, "the drawer dismisses on the third tap, not a fourth")
        XCTAssertNil(answers.current)
    }

    // MARK: - One script per way in (0094)

    /// They are put together from shared questions, so this is what comes out,
    /// spelled out. For an app, not a word of it is new except the "Did you
    /// open" of somebody who has.
    func testEveryWordOfTheOpeningScripts() {
        let reasons = ["Research: Right now I am looking something up.",
                       "A specific task: Right now I am in the middle of something.",
                       "Relaxing: Right now I am chilling.",
                       "Killing time: Right now I am killing time.",
                       "Something else: "]
        let feelings = ["Good: I feel good about this reach.",
                        "Bad: I feel bad about this reach.",
                        "Neutral: I don't feel much either way about it."]
        let opened = ["Yes: I opened Twitter on purpose.",
                      "No: I opened Twitter without meaning to."]
        let reached = ["Yes: I reached for Twitter on purpose.",
                       "No: I reached for Twitter without meaning to."]

        let now = "Where are you up to right now?"
        let banner = "What impulse brought you to Twitter just now?"
        let feeling = "How do you feel about this reach?"

        for (script, words) in [
            (GuidedScript.standard, [("Are you opening Twitter on purpose?", opened),
                                     (now, reasons), (feeling, feelings)]),
            (GuidedScript.standardCustom, [("Are you reaching for Twitter on purpose?", reached),
                                           (now, reasons), (feeling, feelings)]),
            (GuidedScript.fromNotification, [(banner, reasons),
                                             ("Did you open Twitter on purpose?", opened),
                                             (feeling, feelings)]),
            (GuidedScript.fromNotificationCustom, [(banner, reasons),
                                                   ("Did you reach for Twitter on purpose?", reached),
                                                   (feeling, feelings)]),
        ] {
            XCTAssertEqual(script.map { $0.promptText(appName: app) }, words.map(\.0))
            for (question, expected) in zip(script, words.map(\.1)) {
                XCTAssertEqual(question.options.map {
                    "\($0.label): \($0.clause ?? "")"
                        .replacingOccurrences(of: GuidedScript.appToken, with: app)
                }, expected)
            }
        }
    }

    /// All the choosing there is, and none of it leads to a script the copy
    /// rules below have not walked.
    func testWhichScriptAScreenAsks() {
        for (mode, tapped, isCustom, expected) in [
            (.beforeOpening, false, false, "standard"),
            (.beforeOpening, false, true, "standardCustom"),
            (.beforeOpening, true, false, "fromNotification"),
            (.beforeOpening, true, true, "fromNotificationCustom"),
            (.afterClosing, false, false, "afterClosing"),
            (.afterClosing, false, true, "afterClosing"),
            (.afterClosing, true, false, "afterClosing"),
            (.afterClosing, true, true, "afterClosing"),
        ] as [(ReflectionMode, Bool, Bool, String)] {
            let asked = GuidedScript.script(for: mode, tapped: tapped, isCustom: isCustom)
            XCTAssertEqual(scripts.first { $0.script == asked }?.name, expected)
        }
    }

    // MARK: - The scripts' copy rules

    /// `RealWeekDigest.logRow` renders a reach as one line of a markdown table
    /// split on `" | "`, and `WeeklyDigest.loggedAnswers` splits it back to
    /// recover the words. A clause carrying that separator or a newline would
    /// corrupt the parse — silently, a week later, in a document only a model
    /// ever reads.
    func testNoClauseCanBreakTheDigestTable() {
        for (name, script) in scripts {
            for question in script {
                XCTAssertFalse(question.prompt.contains(" | "), "\(name): \(question.prompt)")
                for option in question.options {
                    guard let clause = option.clause else { continue }
                    XCTAssertFalse(clause.contains(" | "), "\(name): \(clause)")
                    XCTAssertFalse(clause.contains("\n"), "\(name): \(clause)")
                    XCTAssertFalse(clause.contains("|"), "\(name): not even a bare pipe: \(clause)")
                }
            }
        }
    }

    /// A composed sentence can be picked as a quote and is linted like any
    /// other copy. The app failing its own lint with words the app wrote is
    /// the specific embarrassment this prevents.
    func testEveryClauseIsLintClean() {
        for (name, script) in scripts {
            for question in script {
                assertLintClean(question.prompt, context: "\(name) prompt")
                for option in question.options {
                    assertLintClean(option.label, context: "\(name) label")
                    if let clause = option.clause {
                        assertLintClean(clause, context: "\(name) clause")
                    }
                }
            }
        }
    }

    /// Chips have to be scannable at arm's length and the drawer keeps one
    /// height, so a label that wraps is a design bug rather than a taste one.
    func testChipLabelsStayShort() {
        for (name, script) in scripts {
            for question in script {
                for option in question.options {
                    XCTAssertLessThanOrEqual(option.label.count, 16, "\(name): \(option.label)")
                }
            }
        }
    }

    /// The drawer keeps one height from the first question to the last, and the
    /// field it writes into does not scroll while it is up. The app's name
    /// comes on top of this.
    func testQuestionsAndSentencesStayShort() {
        for (name, script) in scripts {
            for question in script {
                for text in [question.prompt] + question.options.compactMap(\.clause) {
                    XCTAssertLessThanOrEqual(text.count, 45, "\(name): \(text)")
                }
            }
        }
    }

    private func assertLintClean(_ text: String, context: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(text.contains(ReviewLint.emDash),
                       "\(context): em dash in \"\(text)\"", file: file, line: line)
        let lowered = text.lowercased()
        for phrase in ReviewLint.bannedPhrases {
            XCTAssertFalse(lowered.contains(phrase),
                           "\(context): banned phrase \"\(phrase)\" in \"\(text)\"",
                           file: file, line: line)
        }
        for word in ReviewLint.shameVocabulary {
            XCTAssertFalse(lowered.contains(word),
                           "\(context): shame vocabulary \"\(word)\" in \"\(text)\"",
                           file: file, line: line)
        }
    }

    // MARK: - Provenance

    /// The truth table the intercept resolves through. `buttons` is the narrow
    /// case — the drawer wrote every word and nothing else touched it — and it
    /// is the one the weekly review reads to decide whether the sentence may
    /// be quoted as the user's own.
    func testProvenanceOfTheWords() {
        XCTAssertEqual(InputMethod.resolve(voice: false, keyboard: false, guided: true), .buttons)
        XCTAssertEqual(InputMethod.resolve(voice: false, keyboard: true, guided: false), .typed)
        XCTAssertEqual(InputMethod.resolve(voice: true, keyboard: false, guided: false), .spoken)

        XCTAssertEqual(InputMethod.resolve(voice: false, keyboard: true, guided: true), .mixed,
                       "typing into a composed sentence makes it theirs")
        XCTAssertEqual(InputMethod.resolve(voice: true, keyboard: false, guided: true), .mixed,
                       "so does continuing it out loud")
        XCTAssertEqual(InputMethod.resolve(voice: true, keyboard: true, guided: false), .mixed)
    }

    /// The raw value is in every existing store, so it is not free to rename.
    func testTheStoredNameIsStable() {
        XCTAssertEqual(InputMethod.buttons.rawValue, "buttons")
        XCTAssertEqual(Reach(at: Date(), intercepted: true, reflection: "x",
                             inputMethod: "buttons").inputKind, .buttons)
    }
}

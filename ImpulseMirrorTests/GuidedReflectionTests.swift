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

    /// Both scripts (0087 added the session one). Every copy-rule test below
    /// walks this list, so a third script joins the lints by joining it.
    private let scripts: [(name: String, script: [GuidedQuestion])] = [
        ("standard", GuidedScript.standard),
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
    func testEveryCombinationComposesCleanly() {
        for (name, script) in scripts {
            var picks = Array(repeating: 0, count: script.count)
            while true {
                var answers = GuidedAnswers(script: script)
                picks.forEach { answers.choose($0) }
                let context = "\(name) \(picks.map(String.init).joined(separator: "/"))"
                let sentence = answers.sentence(appName: app)
                XCTAssertNotNil(sentence, context)
                if let sentence {
                    XCTAssertFalse(sentence.contains(GuidedScript.appToken),
                                   "the app-name token must never survive into the words")
                    XCTAssertTrue(sentence.contains(app),
                                  "the first clause always names the app (\(context))")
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
    /// still exports as a null `text`, not as words.)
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

    // MARK: - The script's copy rules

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

    /// Chips have to be scannable at arm's length and the drawer is a fixed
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

    /// The raw value is on the wire (the JSON export) and in every existing
    /// store, so it is not free to rename.
    func testTheStoredNameIsStable() {
        XCTAssertEqual(InputMethod.buttons.rawValue, "buttons")
        XCTAssertEqual(Reach(at: Date(), intercepted: true, reflection: "x",
                             inputMethod: "buttons").inputKind, .buttons)
    }
}

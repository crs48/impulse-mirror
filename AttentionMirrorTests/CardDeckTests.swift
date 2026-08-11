import XCTest
@testable import AttentionMirror

/// The wrapped-deck contract (0045): deterministic card selection, the
/// template deck floor, the per-slot lint, and the resolver that guarantees
/// a complete deck. Model output quality stays lab-session work (0040).
final class CardDeckTests: XCTestCase {

    // MARK: - Composer gates

    func testManifestInvariantsAcrossFixtures() throws {
        for (name, digest) in try DigestFixtures.all() {
            let manifest = CardComposer.manifest(for: digest)
            XCTAssertEqual(manifest.first?.kind, .essay, "\(name): hero first")
            XCTAssertEqual(manifest.last?.kind, .archetype, "\(name): closer last")
            XCTAssertLessThanOrEqual(manifest.count, CardKind.allCases.count, name)
            XCTAssertEqual(manifest.count, Set(manifest.map(\.kind)).count,
                           "\(name): one card per kind")
        }
    }

    func testFreeformWeekDealsTheFullDeck() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let kinds = CardComposer.manifest(for: digest).map(\.kind)
        XCTAssertEqual(kinds, [.essay, .topApp, .clock, .ownWords, .archetype],
                       "a rich week earns every card, in deck order")
    }

    func testCardGatesFollowTheEvidence() throws {
        for (name, digest) in try DigestFixtures.all() {
            let kinds = Set(CardComposer.manifest(for: digest).map(\.kind))
            XCTAssertEqual(kinds.contains(.topApp),
                           (digest.apps.first?.reaches ?? 0) >= CardComposer.topAppFloor, name)
            XCTAssertEqual(kinds.contains(.clock),
                           CardComposer.dominantHour(digest.hourHistogram) != nil, name)
            // `quotable`, not `loggedAnswers` (0071): the gate is whether the
            // week has a line the card may quote verbatim, which is not the
            // same question as whether it has answers.
            XCTAssertEqual(kinds.contains(.ownWords),
                           !digest.quotable.isEmpty, name)
        }
    }

    func testDominantHourNeedsARealPeak() throws {
        XCTAssertNil(CardComposer.dominantHour(Array(repeating: 2, count: 24)),
                     "a flat week has no witching hour")
        var spiked = Array(repeating: 0, count: 24)
        spiked[22] = 9
        XCTAssertEqual(CardComposer.dominantHour(spiked), 22)
        XCTAssertNil(CardComposer.dominantHour(Array(repeating: 0, count: 24)))
        // 9pm leads the completed 58-row log (0046 coherence pass).
        let freeform = try DigestFixtures.load("freeform-week")
        XCTAssertEqual(CardComposer.dominantHour(freeform.hourHistogram), 21)
    }

    func testDeterministicArchetypeRulesRunInOrder() throws {
        let thin = try DigestFixtures.load("thin-week")
        XCTAssertEqual(CardComposer.archetype(for: thin), .theGhost,
                       "a light week is The Ghost before it is anything else")

        var digest = try DigestFixtures.load("freeform-week")
        XCTAssertEqual(CardComposer.archetype(for: digest), .creatureOfHabit,
                       "peak hour 21 (the completed 0046 log) and no stronger rule above it")
        XCTAssertEqual(CardComposer.archetype(for: try DigestFixtures.load("saga-week-3")),
                       .midnightScroller,
                       "the saga's latest-night week peaks at 10pm")
    }

    // MARK: - Template deck floor

    private func templateDeckReview(_ digest: WeeklyDigest) async throws
        -> (WeeklyReview, [CardManifestEntry]) {
        let manifest = CardComposer.manifest(for: digest)
        var review = try await TemplateWriter().write(digest)
        let deck = TemplateWriter.deckCopy(for: digest, manifest: manifest)
        review.cards = deck.copy
        review.archetype = deck.archetype.rawValue
        return (review, manifest)
    }

    func testTemplateDeckIsCompleteAndLintCleanAcrossFixtures() async throws {
        for (name, digest) in try DigestFixtures.all() where digest.meetsEvidenceFloor {
            let (review, manifest) = try await templateDeckReview(digest)
            XCTAssertEqual(review.cards?.count, manifest.count, name)
            for card in review.cards ?? [] {
                XCTAssertFalse(card.title.isEmpty, "\(name)/\(card.kind)")
                XCTAssertFalse(card.caption.isEmpty, "\(name)/\(card.kind)")
            }
            let verdict = ReviewLint.checkDeck(review, against: digest, manifest: manifest)
            XCTAssertTrue(verdict.passed,
                          "\(name): the template deck must be lint-clean by construction: \(verdict)")
        }
    }

    func testTemplateDeckIsDeterministic() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let manifest = CardComposer.manifest(for: digest)
        let a = TemplateWriter.deckCopy(for: digest, manifest: manifest)
        let b = TemplateWriter.deckCopy(for: digest, manifest: manifest)
        XCTAssertEqual(a.copy, b.copy)
        XCTAssertEqual(a.archetype, b.archetype)
    }

    func testTemplateQuotesAUserLineWhenOneQualifies() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let manifest = CardComposer.manifest(for: digest)
        let deck = TemplateWriter.deckCopy(for: digest, manifest: manifest)
        let ownWords = deck.copy.first { $0.kind == CardKind.ownWords.rawValue }
        XCTAssertEqual(ownWords?.caption.first, "\u{201C}",
                       "a qualifying spoken line renders as a real quote")
    }

    func testTemplateEssaySkipsComparisonsOnAFirstWeek() throws {
        let digest = try DigestFixtures.load("first-week")
        let manifest = CardComposer.manifest(for: digest)
        let deck = TemplateWriter.deckCopy(for: digest, manifest: manifest)
        let essay = deck.copy.first { $0.kind == CardKind.essay.rawValue }?.caption ?? ""
        XCTAssertFalse(essay.contains("last week"), "no prior week, no comparisons")
        XCTAssertTrue(essay.contains("first week"), "the first week names itself instead")
    }

    // MARK: - Resolver (CardDeck.build)

    /// 0056 — inverted. `build` used to patch missing slots from the template,
    /// which is the subtlest way a broken generation looked like a good one: a
    /// model returning no card copy produced a carousel byte-identical to the
    /// offline floor while `StoredReview.writer` named the model. An incomplete
    /// deck is now an incomplete generation.
    func testBuildRefusesADeckTheModelDidNotFill() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        let review = try await TemplateWriter().write(digest)   // no cards, no archetype
        XCTAssertNil(CardDeck.build(digest: digest, review: review),
                     "a deck with no model copy must not be patched into looking finished")
    }

    /// A slot present but empty is just as incomplete as one that is absent —
    /// the model answering `{"title": "", "caption": ""}` was the shape that
    /// slipped through before.
    func testBuildRefusesAnEmptySlot() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        var review = try await TemplateWriter().write(digest)
        let manifest = CardComposer.manifest(for: digest)
        review.cards = manifest.map {
            CardCopy(kind: $0.kind.rawValue, title: "A title", caption: "A caption.")
        }
        XCTAssertNotNil(CardDeck.build(digest: digest, review: review))
        review.cards?[1] = CardCopy(kind: manifest[1].kind.rawValue, title: "", caption: "")
        XCTAssertNil(CardDeck.build(digest: digest, review: review))
    }

    /// Rendering something already on disk is a display concern, not a
    /// generation one: a reader looking at last week's cards must never be shown
    /// a hole because a slot has since gone missing.
    func testRenderStillFillsEverySlotForAStoredWeek() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        let review = try await TemplateWriter().write(digest)
        let deck = CardDeck.render(digest: digest, review: review)
        XCTAssertEqual(deck.copy.count, deck.manifest.count)
        for entry in deck.manifest {
            XCTAssertFalse(deck.copy(for: entry)?.caption.isEmpty ?? true, entry.kind.rawValue)
        }
        XCTAssertEqual(deck.archetype, CardComposer.archetype(for: digest))
    }

    func testBuildTakesModelCopyAndDropsInventions() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        var review = try await TemplateWriter().write(digest)
        let manifest = CardComposer.manifest(for: digest)
        review.cards = manifest.map {
            CardCopy(kind: $0.kind.rawValue, title: "The week", caption: "A model-written essay.")
        } + [CardCopy(kind: "sudoku", title: "Nope", caption: "Not a card we asked for.")]
        review.archetype = "Chaos Gremlin"   // not in the closed list
        let deck = try XCTUnwrap(CardDeck.build(digest: digest, review: review))
        XCTAssertEqual(deck.copy(for: deck.manifest[0])?.caption, "A model-written essay.")
        XCTAssertFalse(deck.copy.contains { $0.kind == "sudoku" },
                       "an invented card never reaches the carousel")
        XCTAssertEqual(deck.archetype, CardComposer.archetype(for: digest),
                       "an archetype outside the closed list falls back to the deterministic pick")
    }

    // MARK: - Deck lint

    func testDeckLintCatchesShameVocabulary() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        var (review, manifest) = try await templateDeckReview(digest)
        review.cards = review.cards?.map { card in
            var c = card
            if c.kind == CardKind.topApp.rawValue { c.caption = "A doomscroll of a week." }
            return c
        }
        let verdict = ReviewLint.checkDeck(review, against: digest, manifest: manifest)
        XCTAssertEqual(verdict.shameWord, "doomscroll")
        XCTAssertFalse(verdict.passed)
    }

    func testDeckLintCatchesAnOverlongCaption() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        var (review, manifest) = try await templateDeckReview(digest)
        review.cards = review.cards?.map { card in
            var c = card
            if c.kind == CardKind.clock.rawValue {
                c.caption = Array(repeating: "tick", count: 41).joined(separator: " ")
            }
            return c
        }
        let verdict = ReviewLint.checkDeck(review, against: digest, manifest: manifest)
        XCTAssertEqual(verdict.overLongSlots, [CardKind.clock.rawValue])
    }

    func testDeckLintScopesStatCardNumbersToTheManifest() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        var (review, manifest) = try await templateDeckReview(digest)
        review.cards = review.cards?.map { card in
            var c = card
            if c.kind == CardKind.topApp.rawValue {
                // 2026 is in the digest's global set (weekEnding), but it is
                // not one of this card's facts — scoped lint catches it.
                c.caption = "Instagram, since 2026."
            }
            return c
        }
        let verdict = ReviewLint.checkDeck(review, against: digest, manifest: manifest)
        XCTAssertEqual(verdict.strayNumbers, ["2026"])
    }

    func testDeckLintChecksEssaySlotAtEssayCap() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        var (review, manifest) = try await templateDeckReview(digest)
        review.cards = review.cards?.map { card in
            var c = card
            if c.kind == CardKind.essay.rawValue {
                c.caption = Array(repeating: "week", count: 141).joined(separator: " ")
            }
            return c
        }
        let verdict = ReviewLint.checkDeck(review, against: digest, manifest: manifest)
        XCTAssertEqual(verdict.overLongSlots, [CardKind.essay.rawValue])

        review.cards = review.cards?.map { card in
            var c = card
            if c.kind == CardKind.essay.rawValue {
                c.caption = Array(repeating: "week", count: 120).joined(separator: " ")
            }
            return c
        }
        XCTAssertTrue(ReviewLint.checkDeck(review, against: digest, manifest: manifest)
            .overLongSlots.isEmpty, "120 words is the prompt's own ceiling, not a lint fail")
    }

    // MARK: - Wire format

    func testDecodeReviewKeepsOneSlotPerKindAndDropsUnknowns() {
        let json = """
        {"headline":"h","changed":[],"steady":[],"noticing":"n",
         "cards":[
            {"kind":"essay","title":"a","caption":"b"},
            {"kind":"essay","title":"dupe","caption":"dropped"},
            {"kind":"sudoku","title":"x","caption":"y"}],
         "archetype":"Midnight Scroller"}
        """
        let review = OpenRouterClient.decodeReview(json)
        XCTAssertEqual(review?.cards?.count, 1)
        XCTAssertEqual(review?.cards?.first?.title, "a")
        XCTAssertEqual(review?.archetype, "Midnight Scroller")
    }

    func testDecodeReviewWithoutDeckFieldsStillWorks() {
        let json = #"{"headline":"h","changed":[],"steady":[],"noticing":"n"}"#
        let review = OpenRouterClient.decodeReview(json)
        XCTAssertNotNil(review)
        XCTAssertNil(review?.cards)
    }

    func testDeckSchemaCarriesTheClosedEnums() throws {
        let schema = OpenRouterClient.reviewSchema(deck: true)
        let inner = try XCTUnwrap((schema["json_schema"] as? [String: Any])?["schema"] as? [String: Any])
        let required = try XCTUnwrap(inner["required"] as? [String])
        XCTAssertTrue(required.contains("cards"))
        XCTAssertTrue(required.contains("archetype"))
        let props = try XCTUnwrap(inner["properties"] as? [String: Any])
        let archetype = try XCTUnwrap(props["archetype"] as? [String: Any])
        XCTAssertEqual(archetype["enum"] as? [String], Archetype.allCases.map(\.rawValue))
        let baseRequired = try XCTUnwrap(
            (((OpenRouterClient.reviewSchema(deck: false)["json_schema"] as? [String: Any])?["schema"]
                as? [String: Any])?["required"]) as? [String])
        XCTAssertFalse(baseRequired.contains("cards"),
                       "non-deck requests keep the exact 0040 schema")
    }

    func testDocumentRendersCardsAndArchetypesBlocksOnlyInDeckMode() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let manifest = CardComposer.manifest(for: digest)
        let deckDoc = DigestDocument.render(digest, manifest: manifest)
        XCTAssertTrue(deckDoc.contains("## Cards"))
        XCTAssertTrue(deckDoc.contains("## Archetypes"))
        XCTAssertTrue(deckDoc.contains("- topApp: Instagram"))
        XCTAssertTrue(deckDoc.contains("- Midnight Scroller"))
        let plain = DigestDocument.render(digest)
        XCTAssertFalse(plain.contains("## Cards"),
                       "v1-v5 documents are byte-identical to before 0045")
    }

    func testPromptV6LoadsAndSpeaksDeck() {
        XCTAssertTrue(ReviewPrompt.versions.contains("v6"))
        // Every deck-era prompt (v6 onward) must keep speaking deck; the
        // tone inside it is each version's own business (v8 retired the
        // roast, 0047; v9 restructured the essay, 0048).
        for version in ["v6", "v7", "v8", ReviewPrompt.current] {
            let text = ReviewPrompt.text(version: version)
            XCTAssertTrue(text.contains("mirror, not a coach"), version)
            XCTAssertTrue(text.contains("Cards block"), version)
            XCTAssertTrue(text.contains("Never invent a card"), version)
        }
        // Essay sizing: the prose era fixed 90-120 words; v9 sizes per line.
        for version in ["v6", "v7", "v8"] {
            XCTAssertTrue(ReviewPrompt.text(version: version).contains("90 to 120 words"), version)
        }
        // The roast line is v6/v7 history, frozen in their files.
        XCTAssertTrue(ReviewPrompt.text(version: "v6").contains("The numbers do the roasting"))
        XCTAssertTrue(ReviewPrompt.text(version: "v7").contains("The numbers do the roasting"))
    }
}

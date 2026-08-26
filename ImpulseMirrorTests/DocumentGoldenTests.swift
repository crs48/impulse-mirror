import XCTest
@testable import ImpulseMirror

/// The Swift half of the web bench's drift ratchet (0057).
///
/// The bench in `lab/` reimplements `DigestDocument.render` and
/// `OpenRouterClient.requestBody` in JavaScript, because a bench that cannot
/// build the document from *arbitrary* reach rows cannot test a week that is
/// not already a fixture. A port is a second implementation, and a second
/// implementation drifts — silently, into a bench that measures a request the
/// app never sends and a shortlist that does not survive production.
///
/// So the two implementations are pinned to the same files. This test WRITES
/// `lab/goldens/` from Swift; `lab/tools/conformance.ts` asserts the
/// reproduces them. The ratchet has two sides:
///
/// - Change the Swift format, and this test fails until the goldens are
///   re-recorded (`RECORD_GOLDENS`).
/// - Re-record the goldens, and conformance fails until `lab/src/core/`
///   is updated to match.
///
/// Neither side can move alone. Recording (the `TEST_RUNNER_` prefix is how
/// xcodebuild forwards an environment variable into the simulator process; a
/// bare `RECORD_GOLDENS=1` sets it on xcodebuild and never reaches the test):
///
/// ```sh
/// scripts/record-goldens.sh
/// ```
final class DocumentGoldenTests: XCTestCase {

    /// The request-body golden's fixed inputs. Arbitrary but pinned: the point
    /// is that both implementations build the same bytes from the same facts,
    /// not that these particular facts are special.
    static let bodyFixture = "freeform-week"
    static let bodyModel = "openai/gpt-5.4-mini"
    static let bodyPromptVersion = "v11"
    static let bodyTemperature = 0.6

    // MARK: - The goldens

    func testDocumentGoldensAreCurrent() throws {
        for (name, digest) in try DigestFixtures.all() {
            let rendered = DigestDocument.render(
                digest, manifest: CardComposer.manifest(for: digest))
            try compare(rendered, against: "\(name).md", label: name)
        }
    }

    func testRequestBodyGoldenIsCurrent() throws {
        let digest = try DigestFixtures.load(Self.bodyFixture)
        let manifest = CardComposer.manifest(for: digest)
        let body = OpenRouterClient.requestBody(
            model: Self.bodyModel,
            system: ReviewPrompt.text(version: Self.bodyPromptVersion),
            document: DigestDocument.render(digest, manifest: manifest),
            deck: true,
            temperature: Self.bodyTemperature,
            allowReasoning: true)

        let data = try JSONSerialization.data(withJSONObject: body,
                                              options: [.prettyPrinted, .sortedKeys])
        let json = String(decoding: data, as: UTF8.self) + "\n"
        try compare(json, against: "request-body.json", label: "request body")
    }

    /// The privacy guardrail, asserted where the bench can read it too: the
    /// routing policy is part of the request's identity, and a bench that
    /// dropped `zdr` would rank models on endpoints the app can never use
    /// (0053).
    func testRequestBodyCarriesTheRoutingPolicy() {
        let body = OpenRouterClient.requestBody(
            model: "x/y", system: "s", document: "d", deck: true,
            temperature: 0.6, allowReasoning: true)
        let provider = body["provider"] as? [String: Any]
        XCTAssertEqual(provider?["zdr"] as? Bool, true)
        XCTAssertEqual(provider?["data_collection"] as? String, "deny")
        XCTAssertEqual(provider?["require_parameters"] as? Bool, true)
        XCTAssertEqual(body["max_tokens"] as? Int, 8_000)
        XCTAssertEqual((body["usage"] as? [String: Any])?["include"] as? Bool, true)
    }

    /// `requestBody` must be exactly what `generate` sends — the extraction
    /// (0057) is only worth anything if the two cannot diverge. Proven by
    /// pointing the client at a local capture server and reading the bytes
    /// off the wire.
    func testGenerateSendsTheExtractedBody() async throws {
        let digest = try DigestFixtures.load("light-week")
        let manifest = CardComposer.manifest(for: digest)
        let capture = CapturingProtocol.self
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [capture]
        CapturingProtocol.captured = nil

        let client = OpenRouterClient(apiKey: "test", session: URLSession(configuration: config))
        _ = try? await client.generate(digest: digest, systemPrompt: "sys",
                                       model: .init(id: "a/b", name: "b",
                                                    promptPricePerToken: 0,
                                                    completionPricePerToken: 0,
                                                    supportsStructuredOutputs: true),
                                       temperature: 0.6, allowReasoning: true,
                                       manifest: manifest)

        let sent = try XCTUnwrap(CapturingProtocol.captured)
        let expected = OpenRouterClient.requestBody(
            model: "a/b", system: "sys",
            document: DigestDocument.render(digest, manifest: manifest),
            deck: true, temperature: 0.6, allowReasoning: true)
        XCTAssertEqual(try canonical(sent), try canonical(expected),
                       "generate() must send exactly what requestBody() builds")
    }

    /// The lab's "preview what gets sent" and the web bench's document panel
    /// must show the same bytes the request carries. All three go through
    /// `DigestDocument.preview`, and this pins that expression to the goldens
    /// the bench is checked against — so "the two previews agree" is a
    /// property, not a coincidence someone re-checks by eye.
    func testThePreviewIsTheRequestDocument() throws {
        for (name, digest) in try DigestFixtures.all() {
            let preview = DigestDocument.preview(for: digest, deckMode: true)
            try compare(preview, against: "\(name).md", label: "\(name) preview")

            // Deck mode off is the other half of the toggle: no Cards block,
            // and nothing else different.
            let plain = DigestDocument.preview(for: digest, deckMode: false)
            XCTAssertFalse(plain.contains("## Cards"), name)
            XCTAssertTrue(preview.hasPrefix(plain.trimmingCharacters(in: .newlines)),
                          "\(name): deck mode only APPENDS; it must not change the rest")
        }
    }

    /// A decoded `WeeklyReview`, written for the bench's zod schema to check
    /// itself against (0058).
    ///
    /// The document golden pins what we SEND. Nothing pinned what comes BACK,
    /// so a Swift-side change to `reviewSchema` — a renamed field, a new card
    /// kind — would break the bench's parser at runtime with no test failing
    /// first. This is the smallest artefact that closes that: one review with
    /// every field populated, including one card per kind.
    func testDecodedReviewGoldenIsCurrent() throws {
        let review = WeeklyReview(
            headline: "A week of quick reaches.",
            changed: ["Instagram: more than last week."],
            steady: ["Reddit: about the same."],
            noticing: "You keep saying it will be quick.",
            cards: CardKind.allCases.map {
                CardCopy(kind: $0.rawValue, title: "A title",
                         caption: "A caption that stays inside its cap.")
            },
            archetype: Archetype.midnightScroller.rawValue)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let json = String(decoding: try encoder.encode(review), as: UTF8.self) + "\n"
        try compare(json, against: "decoded-review.json", label: "decoded review")
    }

    // MARK: - The deck-mode wire format (moved from CardDeckTests, 0080 swap)
    //
    // The deck is retired, but the document's Cards/Archetypes blocks and the
    // response schema's card slots are exactly what the goldens above pin —
    // the ratchet's whole subject. These unit pins keep the surviving deck-
    // mode machinery honest until WP10 retires the bench's deck mode, at
    // which point they go with it.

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

    // MARK: - Plumbing

    private func compare(_ produced: String, against file: String,
                         label: String) throws {
        let url = Self.goldensDir.appendingPathComponent(file)
        guard ProcessInfo.processInfo.environment["RECORD_GOLDENS"] == nil else {
            try FileManager.default.createDirectory(at: Self.goldensDir,
                                                    withIntermediateDirectories: true)
            try produced.write(to: url, atomically: true, encoding: .utf8)
            return
        }
        guard let golden = try? String(contentsOf: url, encoding: .utf8) else {
            return XCTFail("""
                \(label): missing golden \(file). Record with \
                scripts/record-goldens.sh, then update lab/src/core/ to match.
                """)
        }
        guard produced != golden else { return }

        // Deliberately NOT XCTAssertEqual: these documents run to 12 KB, and a
        // full dump of both sides buries the one line that says what to do.
        XCTFail("""
            \(label): the model-facing format changed.
            \(Self.firstDifference(produced, golden))

            Fix: run scripts/record-goldens.sh, then update the JavaScript port
            in lab/src/core/ (document.ts / composer.ts / request.ts) until
            `node lab/tools/conformance.ts` passes again. Both sides move
            together or neither moves.
            """)
    }

    /// Line, offset, and both sides in context — the same shape
    /// `lab/tools/conformance.ts` prints, so the two halves of the ratchet
    /// read alike when they fail.
    private static func firstDifference(_ produced: String, _ golden: String) -> String {
        let a = Array(produced), b = Array(golden)
        var i = 0
        while i < a.count, i < b.count, a[i] == b[i] { i += 1 }
        let line = a[0..<i].filter { $0 == "\n" }.count + 1
        func context(_ chars: [Character]) -> String {
            let lower = max(0, i - 40), upper = min(chars.count, i + 60)
            return String(chars[lower..<upper]).debugDescription
        }
        return """
            first difference at line \(line) (offset \(i))
              produced: \(context(a))
              golden:   \(context(b))
            """
    }

    private func canonical(_ object: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object,
                                              options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    /// `lab/goldens/`, found by walking up from this file — the tests run in a
    /// simulator, so there is no other way to reach the working tree.
    static var goldensDir: URL {
        URL(fileURLWithPath: #filePath)      // ImpulseMirrorTests/DocumentGoldenTests.swift
            .deletingLastPathComponent()     // ImpulseMirrorTests/
            .deletingLastPathComponent()     // repo root
            .appendingPathComponent("lab/goldens")
    }
}

/// Captures the request body without sending it, then answers with something
/// deliberately undecodable — the test is about what went out, not what came
/// back.
private final class CapturingProtocol: URLProtocol {
    nonisolated(unsafe) static var captured: Any?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // URLSession moves httpBody into a stream by the time a protocol sees it.
        let data = request.httpBody ?? request.httpBodyStream.map { stream -> Data in
            stream.open()
            defer { stream.close() }
            var out = Data()
            var buf = [UInt8](repeating: 0, count: 4_096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                out.append(contentsOf: buf[0..<n])
            }
            return out
        } ?? Data()
        Self.captured = try? JSONSerialization.jsonObject(with: data)

        let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

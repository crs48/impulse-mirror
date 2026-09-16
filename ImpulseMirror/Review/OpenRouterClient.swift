import Foundation

/// The repo's first HTTP client (0040): OpenRouter's models catalog and
/// chat/completions, shaped for the review lab. The request body is the exact
/// wire format the 0039 worker will speak, so the production fallback later is
/// a base URL and auth-header change, not a rewrite.
struct OpenRouterClient {
    /// One catalog row, with the per-token prices the lab uses for real cost
    /// math (and as the fallback when a response omits `usage.cost`).
    struct Model: Identifiable, Hashable {
        let id: String            // e.g. "google/gemini-3.1-flash-lite"
        let name: String
        let promptPricePerToken: Double
        let completionPricePerToken: Double
        let supportsStructuredOutputs: Bool
    }

    struct Generation {
        let review: WeeklyReview
        let promptTokens: Int
        let completionTokens: Int
        /// Thinking tokens, where the provider itemizes them (0046). Billed
        /// inside completionTokens; surfaced so lab cards can attribute cost.
        let reasoningTokens: Int?
        /// USD. From `usage.cost` when OpenRouter returns it (requested via
        /// `usage: {include: true}`), otherwise computed from catalog prices —
        /// the 0040 "verify the shape, fall back to price math" rule as code.
        let costUSD: Double
        let costWasReported: Bool
        let latencyMs: Int
    }

    var apiKey: String
    var session: URLSession = .shared

    /// DEBUG builds accept `-openRouterBaseURL http://localhost:PORT/api/v1`,
    /// which is what `scripts/verify-weekly-review.sh` points at the fake
    /// provider (0056), **or** `AM_OPENROUTER_BASE_URL` for a harness that
    /// drives the app from a test process and so has an environment rather
    /// than an argument vector (0061 — see `DebugOverride`; no current harness
    /// uses it).
    /// The device talks to OpenRouter *directly* — review content never goes
    /// through our desk — so a full-stack harness has to be able to redirect
    /// this leg too, or it can only test half the loop.
    ///
    /// Release ignores both. A shipping build must not be steerable to another
    /// inference host by anything, including itself: that would be a way to make
    /// the app send a user's reflections somewhere they did not choose.
    static var base: URL {
        #if DEBUG
        if let override = DebugOverride.url(argument: "-openRouterBaseURL",
                                            environment: "AM_OPENROUTER_BASE_URL") {
            return override
        }
        #endif
        return URL(string: "https://openrouter.ai/api/v1")!
    }
    /// Attribution headers OpenRouter shows on its dashboards. Harmless, useful.
    private var headers: [String: String] {
        ["Authorization": "Bearer \(apiKey)",
         "Content-Type": "application/json",
         "HTTP-Referer": Legal.site.absoluteString,
         "X-Title": "Impulse Mirror"]
    }

    // MARK: - Catalog

    func models() async throws -> [Model] {
        var req = URLRequest(url: Self.base.appendingPathComponent("models"))
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let (data, resp) = try await session.data(for: req)
        try Self.throwOnHTTPError(data: data, resp: resp)

        struct Catalog: Decodable {
            struct Row: Decodable {
                struct Pricing: Decodable { let prompt: String?; let completion: String? }
                let id: String
                let name: String?
                let pricing: Pricing?
                let supported_parameters: [String]?
            }
            let data: [Row]
        }
        return try JSONDecoder().decode(Catalog.self, from: data).data.map { row in
            Model(id: row.id,
                  name: row.name ?? row.id,
                  promptPricePerToken: Double(row.pricing?.prompt ?? "") ?? 0,
                  completionPricePerToken: Double(row.pricing?.completion ?? "") ?? 0,
                  supportsStructuredOutputs:
                    row.supported_parameters?.contains("structured_outputs") ?? false)
        }
    }

    // MARK: - Generation

    /// One review generation (0040): strict JSON schema, providers that can't
    /// honour it excluded (`require_parameters`), output capped, usage
    /// accounting on. Reasoning defaults ON (0046): the review is a synthesis
    /// over ~8K tokens of logs, transcripts and history, which is what a
    /// thinking budget is for. OpenRouter derives the budget from
    /// `max_tokens` (medium effort ≈ half), so the cap funds the thinking;
    /// the JSON answer itself is unchanged and still schema-bound.
    /// The routing policy every review request carries (0053).
    ///
    /// **`zdr` and `data_collection` are the privacy guardrail, and they are not
    /// optional.** The digest is the most sensitive thing this app holds — app
    /// names, hours, and the user's own reflections in their own words — and
    /// `privacy.md` tells people it goes straight to the provider. That promise
    /// is only worth what the provider does with it afterwards:
    ///
    /// - `data_collection: "deny"` excludes any endpoint that stores or trains
    ///   on the payload.
    /// - `zdr: true` narrows further to endpoints that retain nothing at all.
    ///
    /// Verified to change routing rather than be quietly ignored: the same model
    /// serves from `Google AI Studio` unconstrained and from `Google` under
    /// these two flags.
    ///
    /// A deliberate consequence: if no ZDR endpoint exists for the chosen model,
    /// OpenRouter returns 404 "No endpoints found" and the review falls to the
    /// on-device template floor. **That is the correct trade** — a week rendered
    /// by the offline writer is a complete, true review (0038), and it is a much
    /// smaller loss than sending someone's reflections to an endpoint that keeps
    /// them. Never relax these to fix a 404; change the model instead.
    ///
    /// `require_parameters` is unrelated and pre-existing: it makes every sent
    /// field a hard routing constraint (see the relaxation ladder below).
    static let providerPolicy: [String: Any] = [
        "require_parameters": true,
        "data_collection": "deny",
        "zdr": true,
    ]

    /// The wire body for one generation, in one place so it can be *inspected*
    /// rather than only sent (0057). The web bench reimplements this in
    /// JavaScript, and `DocumentGoldenTests` serializes what this returns into
    /// `lab/goldens/request-body.json` so the port is held to it byte for byte:
    /// a bench that measures a different request measures nothing.
    ///
    /// Pure and side-effect free — every network concern (the ladder, retries,
    /// decoding) stays in `generate`.
    static func requestBody(model: String,
                            system: String,
                            document: String,
                            deck: Bool,
                            temperature: Double,
                            allowReasoning: Bool) -> [String: Any] {
        [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": document],
            ],
            "response_format": reviewSchema(deck: deck),
            "provider": providerPolicy,
            // The cap funds two things at once (0045/0046): the answer JSON
            // (prose ~200 words; a full deck ~2K, since 900 truncated real
            // responses mid-JSON) and the thinking budget, which OpenRouter
            // derives FROM max_tokens (medium effort ≈ half). 8,000 keeps
            // ~4K of answer room under the worst (deck + long think) case —
            // a ceiling, not a target: only generated tokens bill, and the
            // truncation rung below catches any model that still overruns.
            "max_tokens": 8_000,
            "temperature": temperature,
            "usage": ["include": true],
            "reasoning": allowReasoning ? ["effort": "medium"] : ["enabled": false],
        ]
    }

    func generate(digest: WeeklyDigest,
                  systemPrompt: String,
                  model: Model,
                  temperature: Double,
                  allowReasoning: Bool = true,
                  manifest: [CardManifestEntry]? = nil) async throws -> Generation {
        // 0041 — the three-layer markdown document: fenced numbers JSON, reach
        // log table, reflection transcripts. Still data, still its own turn,
        // never interpolated into the instructions (0038 injection posture).
        // 0045 — deck mode: passing a manifest appends the Cards and
        // Archetypes blocks and switches to the card-slot schema.
        let document = DigestDocument.render(digest, manifest: manifest)

        let body = Self.requestBody(model: model.id,
                                    system: systemPrompt,
                                    document: document,
                                    deck: manifest != nil,
                                    temperature: temperature,
                                    allowReasoning: allowReasoning)

        // The relaxation ladder. `require_parameters` makes every sent field a
        // hard routing constraint, and the catalog's supported_parameters is a
        // UNION across a model's providers, so demanding structured_outputs AND
        // reasoning control can empty the endpoint set (404 "No endpoints
        // found"). Relax stepwise, always keeping the strict schema: reasoning
        // explicitly OFF (a truncated think retries with the whole cap — just
        // removing the key would only revert to the provider default, which
        // for reasoning-by-default models is not off), then no reasoning
        // field at all (for endpoints that 400 on the disable, e.g. Grok's
        // "Reasoning is mandatory"), then stop requiring parameter support.
        var attempts: [[String: Any]] = [body]
        if allowReasoning {
            var b = body
            b["reasoning"] = ["enabled": false]
            attempts.append(b)
        }
        if var keyless = attempts.last {
            keyless.removeValue(forKey: "reasoning")
            attempts.append(keyless)
        }
        if var last = attempts.last {
            // Drop `require_parameters` ONLY — never the whole `provider`
            // object. It also carries `data_collection: deny` and `zdr: true`
            // (0053), and removing it would relax a routing 404 into a request
            // that ships the digest to an endpoint permitted to retain it. The
            // ladder exists to widen the *parameter* constraint, not the privacy
            // one; a week on the template floor is the acceptable outcome here,
            // a retained reflection is not.
            var policy = Self.providerPolicy
            policy.removeValue(forKey: "require_parameters")
            last["provider"] = policy
            attempts.append(last)
        }

        var routingError: Error = ReviewError.malformedResponse
        for attempt in attempts {
            do {
                return try await send(attempt, model: model)
            } catch let error as ReviewError {
                // 404: routing found no endpoint for the parameter set.
                // 400: an endpoint rejected a parameter outright (e.g. Grok's
                // "Reasoning is mandatory ... cannot be disabled"). Both mean
                // "this request shape, not this request" — relax and retry.
                // Auth, payment, and rate errors (401/402/403/429) throw as-is.
                if case .upstream(let status, _) = error, status == 400 || status == 404 {
                    routingError = error
                    continue
                }
                // A model that thinks past its budget truncates mid-JSON even
                // at 8K (0046, seen in the saga run). The next rung drops the
                // reasoning field, so the retry has the whole cap to answer in.
                if case .truncated = error {
                    routingError = error
                    continue
                }
                throw error
            }
        }
        throw routingError
    }

    private func send(_ body: [String: Any],
                      model: Model) async throws -> Generation {
        var req = URLRequest(url: Self.base.appendingPathComponent("chat/completions"))
        req.httpMethod = "POST"
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let started = Date()
        let (data, resp) = try await session.data(for: req)
        let latencyMs = Int(Date().timeIntervalSince(started) * 1000)
        try Self.throwOnHTTPError(data: data, resp: resp)

        struct Response: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
                let finish_reason: String?
            }
            struct Usage: Decodable {
                struct CompletionDetails: Decodable { let reasoning_tokens: Int? }
                let prompt_tokens: Int?
                let completion_tokens: Int?
                let completion_tokens_details: CompletionDetails?
                let cost: Double?
            }
            let choices: [Choice]
            let usage: Usage?
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard let content = decoded.choices.first?.message.content,
              let review = Self.decodeReview(content) else {
            // A response cut off by max_tokens decodes as garbage JSON; name
            // the real problem so the lab card is diagnosable from the UI
            // (0040) instead of reading as a schema failure.
            if decoded.choices.first?.finish_reason == "length" {
                throw ReviewError.truncated
            }
            throw ReviewError.malformedResponse
        }

        let inTok = decoded.usage?.prompt_tokens ?? 0
        let outTok = decoded.usage?.completion_tokens ?? 0
        let computed = Double(inTok) * model.promptPricePerToken
                     + Double(outTok) * model.completionPricePerToken
        return Generation(review: review,
                          promptTokens: inTok,
                          completionTokens: outTok,
                          reasoningTokens:
                            decoded.usage?.completion_tokens_details?.reasoning_tokens,
                          costUSD: decoded.usage?.cost ?? computed,
                          costWasReported: decoded.usage?.cost != nil,
                          latencyMs: latencyMs)
    }

    // MARK: - Pieces

    /// Stable key order so identical digests produce identical request bytes,
    /// which keeps prompt A/Bs and any future caching honest.
    static let digestEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    /// The four prose sections, plus the 0045
    /// card slots when deck mode is on. Strict mode requires every property
    /// listed in `required`; optionality is expressed as a nullable type, not
    /// an absent key. Deliberately NO `maxItems`: Anthropic's structured-output
    /// dialect rejects it ("For 'array' type, property 'maxItems' is not
    /// supported"). The up-to-3 cap lives in the prompt and is enforced
    /// client-side in `decodeReview`; the per-slot word caps are the deck
    /// lint's job. Non-deck requests keep the exact 0040 schema, so v1-v5 lab
    /// runs stay byte-identical.
    static func reviewSchema(deck: Bool) -> [String: Any] {
        var required = ["headline", "changed", "steady", "noticing"]
        var properties: [String: Any] = [
            "headline": ["type": "string"],
            "changed": ["type": "array", "items": ["type": "string"]],
            "steady": ["type": "array", "items": ["type": "string"]],
            "noticing": ["type": "string"],
        ]
        if deck {
            required += ["cards", "archetype"]
            properties["cards"] = [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["kind", "title", "caption"],
                    "properties": [
                        "kind": ["type": "string",
                                 "enum": CardKind.allCases.map(\.rawValue)],
                        "title": ["type": "string"],
                        "caption": ["type": "string"],
                    ],
                ],
            ]
            // The closed list as a schema enum: the model cannot invent an
            // archetype even before the client-side fallback gets a say.
            properties["archetype"] = ["type": "string",
                                       "enum": Archetype.allCases.map(\.rawValue)]
        }
        return [
            "type": "json_schema",
            "json_schema": [
                "name": "weekly_review",
                "strict": true,
                "schema": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": required,
                    "properties": properties,
                ],
            ],
        ]
    }

    /// Strict schema output should be bare JSON; tolerate a code fence anyway,
    /// since a review lost to backticks helps nobody.
    static func decodeReview(_ content: String) -> WeeklyReview? {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard var review = try? JSONDecoder().decode(WeeklyReview.self, from: Data(text.utf8)) else {
            return nil
        }
        // The up-to-3 section cap, enforced here because the schema can't
        // carry maxItems everywhere (Anthropic's dialect rejects it).
        review.changed = Array(review.changed.prefix(3))
        review.steady = Array(review.steady.prefix(3))
        // 0045 — one slot per kind at most; duplicates keep the first, and a
        // kind outside the enum drops (the resolver template-fills the gap).
        if let cards = review.cards {
            var seen = Set<String>()
            review.cards = cards.filter { card in
                CardKind(rawValue: card.kind) != nil && seen.insert(card.kind).inserted
            }
        }
        return review
    }

    private static func throwOnHTTPError(data: Data, resp: URLResponse) throws {
        guard let http = resp as? HTTPURLResponse else { throw ReviewError.malformedResponse }
        guard !(200...299).contains(http.statusCode) else { return }
        struct APIError: Decodable {
            struct Meta: Decodable { let raw: String?; let provider_name: String? }
            struct Inner: Decodable { let message: String?; let metadata: Meta? }
            let error: Inner?
        }
        // OpenRouter's top-level message is often just "Provider returned
        // error"; the provider's actual complaint hides in metadata.raw.
        // Surface both (truncated) so lab cards can be diagnosed from the UI.
        let inner = (try? JSONDecoder().decode(APIError.self, from: data))?.error
        var parts: [String] = []
        if let m = inner?.message { parts.append(m) }
        if let p = inner?.metadata?.provider_name { parts.append("via \(p)") }
        if let raw = inner?.metadata?.raw { parts.append(String(raw.prefix(300))) }
        throw ReviewError.upstream(status: http.statusCode,
                                   message: parts.isEmpty ? nil : parts.joined(separator: " · "))
    }
}

/// The `.byok` writer (0039 Track A): the developer's own key, straight to
/// OpenRouter, DEBUG lab only. The worker mode (0039 Track C) reuses
/// `OpenRouterClient` with a different base URL and no client-side key.
struct OpenRouterWriter: ReviewWriter {
    let client: OpenRouterClient
    let model: OpenRouterClient.Model
    let systemPrompt: String
    var temperature: Double = 0.6
    /// 0045 — deck mode: compose the card manifest and ask for slot copy too.
    var deckMode: Bool = false

    var name: String { model.id }
    var isAvailable: Bool { !client.apiKey.isEmpty }

    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        guard digest.meetsEvidenceFloor else { throw ReviewError.belowEvidenceFloor }
        let manifest = deckMode ? CardComposer.manifest(for: digest) : nil
        return try await client.generate(digest: digest, systemPrompt: systemPrompt,
                                         model: model, temperature: temperature,
                                         manifest: manifest).review
    }
}

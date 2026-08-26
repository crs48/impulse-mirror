import Foundation

/// The client half of the study generate protocol (0080 finding 3, WP5):
/// present the study credit the provision handshake issued, ask the section
/// questions, and validate what comes back. `ProvisionedKey`'s conventions
/// throughout — same `deskBaseURL`, same injectable `URLSession`, same status
/// vocabulary (a refusal is `.missingKey`, a transport fault is `.upstream`).
///
/// ## What the answers may carry, and what happens to the rest
///
/// Answers are IDS INTO DATA THE DEVICE ALREADY HOLDS — never text (the one
/// exception, a pile's name, must be a verbatim fragment of a member
/// reflection, and `StudyMetrics` dissolves any pile that is not). Validation
/// is per answer, mirroring the desk's own rule: an answer that fails to
/// decode (unknown `kind`, unknown cluster id — `ClusterID` decoding throws,
/// which is the type enforcing the enum-only rule) is DROPPED, never repaired,
/// and the renderer's hide-on-empty covers the hole. A hostile desk can
/// therefore cost a report its AI sections and nothing else.
enum StudyDeskClient {

    // MARK: - The request (wire mirror of `studyQuestionRequest`)

    /// The one generate call's body. Mirrors the zod `studyQuestionRequest` in
    /// `server/src/contracts/study.ts` — a mirror the frozen Swift contracts
    /// file predates (flagged in the WP5 report), so it lives here beside its
    /// only caller.
    struct QuestionRequest: Encodable, Equatable {
        struct Reflection: Codable, Equatable {
            /// Lowercased UUID string — the week instance's key form.
            let id: String
            let text: String
        }

        struct Question: Codable, Equatable {
            let kind: String        // "classify" | "piles" | "quotes"
            let reflections: [Reflection]
        }

        let schema = 1
        let family: String
        let questions: [Question]

        /// The zod schema caps a reflection at 4000 characters and refuses the
        /// whole call over one long outlier; the device trims BEFORE the wire
        /// so a paragraph-writer's week still classifies. Trimming here never
        /// touches what the report prints — the report quotes the stored row.
        static func reflection(id: UUID, text: String) -> Reflection {
            Reflection(id: id.uuidString.lowercased(),
                       text: String(text.prefix(4000)))
        }
    }

    // MARK: - The answers (validated union)

    enum Answer: Equatable {
        case classify(StudyDeskAnswer.Classify)
        case piles(StudyDeskAnswer.Piles)
        case quotes(StudyDeskAnswer.Quotes)

        var kind: String {
            switch self {
            case .classify: "classify"
            case .piles: "piles"
            case .quotes: "quotes"
            }
        }
    }

    /// One generate call. Throws `.missingKey` when no answers are coming from
    /// this credit EVER (403 unknown credit, 429 `exhausted` — retrying cannot
    /// help, the caller renders without AI sections), `.upstream` for faults
    /// worth a later retry. A 200 parses lossily: hostile or malformed answers
    /// drop individually, and a body that is not even JSON is an empty answer
    /// list rather than a stuck study.
    static func generate(credit: String,
                         request: QuestionRequest,
                         session: URLSession = .shared) async throws -> [Answer] {
        struct Body: Encodable {
            let credit: String
            let request: QuestionRequest
        }
        var req = URLRequest(url: ProvisionedKey.deskBaseURL
            .appendingPathComponent("v1/study/generate"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(Body(credit: credit, request: request))

        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 403 { throw ReviewError.missingKey }
        if status == 429 {
            // `exhausted` is this credit's cap spent — permanent, same class
            // as a refusal. A bare rate limit clears on its own and retries.
            struct Refusal: Decodable { let error: String? }
            let reason = (try? JSONDecoder().decode(Refusal.self, from: data))?.error
            if reason == "exhausted" { throw ReviewError.missingKey }
            throw ReviewError.upstream(status: status, message: "study desk")
        }
        guard status == 200 else {
            throw ReviewError.upstream(status: status, message: "study desk")
        }

        let asked = Set(request.questions.map(\.kind))
        return parse(data, askedKinds: asked)
    }

    /// Parse and validate a generate response body. Exported (and pure) so the
    /// hostile cases are unit-testable without a stub server — the shape of
    /// `parseStudyAnswers` on the desk side, re-enforced here because the
    /// device trusts the desk exactly as far as the desk trusts the model.
    ///
    /// Enforced: only kinds that were asked come back, at most one answer per
    /// kind (first valid wins), and each element decodes against the frozen
    /// `Contracts.swift` types or is dropped alone.
    static func parse(_ data: Data, askedKinds: Set<String>) -> [Answer] {
        struct Wire: Decodable {
            let answers: [LossyAnswer]
        }
        guard let wire = try? JSONDecoder().decode(Wire.self, from: data) else {
            return []
        }
        var seen = Set<String>()
        var out: [Answer] = []
        for lossy in wire.answers {
            guard let answer = lossy.answer,
                  askedKinds.contains(answer.kind),
                  seen.insert(answer.kind).inserted else { continue }
            out.append(answer)
        }
        return out
    }

    /// Decodes one answer element, swallowing its own failure — `superDecoder`
    /// semantics give each element an independent fate, which is the contract
    /// ("one invalid answer rejects THAT answer, not the call").
    private struct LossyAnswer: Decodable {
        let answer: Answer?

        private enum Kind: String, CodingKey { case kind }

        init(from decoder: Decoder) throws {
            let kind = try? decoder.container(keyedBy: Kind.self)
                .decode(String.self, forKey: .kind)
            switch kind {
            case "classify":
                answer = (try? StudyDeskAnswer.Classify(from: decoder)).map(Answer.classify)
            case "piles":
                answer = (try? StudyDeskAnswer.Piles(from: decoder)).map(Answer.piles)
            case "quotes":
                answer = (try? StudyDeskAnswer.Quotes(from: decoder)).map(Answer.quotes)
            default:
                answer = nil
            }
        }
    }
}

// MARK: - The credit vault

/// Where the study credit lives between purchase and report (WP5).
///
/// The provision handshake's `recordProvisioned` step exists so that "by the
/// time the transaction finishes, the device remembers the study exists"
/// (StudyPurchase's header) — and the credit string is the part worth
/// remembering, because the generate call presents it at report time. It is a
/// credential, so it follows `ProvisionedKey`'s storage law, not the store's:
/// Keychain plus an in-process memo, never UserDefaults, never a SwiftData
/// row (0065's encrypted-field rule is for the user's words; a desk-minted
/// token has no business syncing between devices).
///
/// One slot, deliberately: studies are single-active (`StudyStore`), so at
/// most one credit is ever awaiting its report. Losing the slot is recoverable
/// by construction — the desk re-issues the SAME credit for a re-presented
/// JWS, and StoreKit's transaction history re-surfaces the purchase.
@MainActor
enum StudyCreditVault {
    private static let keychainKey = "study.credit"
    private static var memo: Stored??

    struct Stored: Codable, Equatable {
        let credit: String
        let transactionId: String?
        let tier: StudyTier
    }

    /// Called from the purchase wiring between provision and `finish()`.
    static func store(_ credit: StudyPurchase.Credit) {
        let stored = Stored(credit: credit.credit,
                            transactionId: credit.transactionId,
                            tier: credit.tier)
        memo = stored
        if let data = try? JSONEncoder().encode(stored) {
            KeychainItem.set(String(decoding: data, as: UTF8.self), for: keychainKey)
        }
    }

    static func current() -> Stored? {
        if let memo { return memo }
        let stored = KeychainItem.get(keychainKey)
            .flatMap { try? JSONDecoder().decode(Stored.self, from: Data($0.utf8)) }
        memo = .some(stored)
        return stored
    }

    /// The credit for one study, matched STRICTLY on the transaction that
    /// bought it. A study minted without a purchase — the demo study (D4),
    /// test rows — has no credit and gets no desk call; the renderer's
    /// hide-on-empty covers the AI sections honestly.
    static func credit(for study: Study) -> String? {
        guard let stored = current(), let txn = study.purchaseTxnId else { return nil }
        return stored.transactionId == txn ? stored.credit : nil
    }

    static func clear() {
        memo = .some(nil)
        KeychainItem.delete(keychainKey)
    }
}

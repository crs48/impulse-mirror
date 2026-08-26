import Foundation

/// The finish ping (0063).
///
/// `ReviewRunLog` is the receipt the *device* keeps; this is the one sentence of
/// it the desk gets to see. The gap it closes: `entitlements.issued_at` moves
/// when an install renews a key, so the desk has always known that a device
/// woke up and **tried** — and has never known what happened next. A produced
/// week told nobody. A failed week reached Sentry with every identifier scrubbed
/// off it (`CrashReporter.scrub` nils `event.user` and sessions are off), so
/// "how many weeks were abandoned" was answerable and "whose" was not.
///
/// ## What is in it, and why nothing else is
///
/// A week key, a terminal outcome, and a closed-vocabulary error code. Every
/// field is an enum or a `telemetryCode`, exactly like `FailureRecord` and
/// `ReviewRun` — **there is no place to put content, by construction**, and
/// `ReviewReceiptTests` pins the key set so growing one is a deliberate act with
/// a failing test attached rather than a drift.
///
/// The next tempting field is always a good idea in isolation: the wake source,
/// how long generation took, which model wrote it. Each turns an availability
/// signal into a usage trace, and the schema is the place that refuses them.
///
/// ## Owed until acknowledged
///
/// Modelled on `ReviewOutbox`, and for the same reason: a POST that fails must
/// not lose the fact. A receipt is owed from the moment a week settles until the
/// desk answers 202, and it rides the next wake if the first attempt cannot
/// reach anybody. It is never on the generation path — a desk that is down must
/// cost us a *metric*, never somebody's review.
struct ReviewReceipt: Codable, Equatable {
    /// The device's own close key, verbatim. Never recomputed at the desk: the
    /// close is local to this phone's timezone and DST, so a server-side week
    /// would drift from it twice a year and double-count both times.
    let week: String
    /// Terminal states only. `retry` is deliberately unrepresentable — an
    /// unsettled week is the pipeline still working, not a delivery outcome.
    let outcome: String
    /// `ReviewError.telemetryCode`, or one of the coordinator's own two codes.
    let errorCode: String?

    /// Which outcomes are worth a receipt. `.retry` is absent by design; the
    /// desk's CHECK constraint refuses it too.
    static func isReportable(_ outcome: ReviewRun.Outcome) -> Bool {
        switch outcome {
        case .produced, .silent, .failed: true
        case .retry: false
        }
    }
}

/// How this install proves which subscription it is.
///
/// Deliberately the **same credential the key route already takes** — the JWS if
/// this install pays, the pilot id if it does not. No new identifier is minted
/// for delivery tracking, which is what keeps the privacy disclosure a small
/// edit to a sentence that already exists rather than a new one.
enum ReceiptCredential: Equatable {
    case entitled(jws: String)
    case pilot(id: String)
}

/// The owed-receipt queue and its transport.
@MainActor
enum ReviewReceiptOutbox {
    static let storageKey = "wrapped.receiptsOwed"

    /// Bounded like `ReviewOutbox`'s ledger. A device that cannot reach the desk
    /// for a month has a bigger problem than its telemetry backlog, and an
    /// unbounded queue in UserDefaults is a slow leak nobody would notice.
    static let limit = 8

    /// What is still owed, oldest first.
    static func owed(_ defaults: UserDefaults = .standard) -> [ReviewReceipt] {
        guard let data = defaults.data(forKey: storageKey),
              let rows = try? JSONDecoder().decode([ReviewReceipt].self, from: data)
        else { return [] }
        return rows
    }

    /// Record that a settled week owes the desk a receipt.
    ///
    /// Synchronous and cheap on purpose: this is called from inside
    /// `generateWeek`'s settle paths, where anything that can suspend is
    /// something that can go wrong between a review being on disk and the week
    /// being latched.
    static func owe(week: String,
                    outcome: ReviewRun.Outcome,
                    errorCode: String? = nil,
                    defaults: UserDefaults = .standard) {
        guard ReviewReceipt.isReportable(outcome) else { return }
        var rows = owed(defaults)
        // Replace rather than append: the desk's primary key is (id, week), so a
        // week that settles `failed` and later `produced` via "Try again" must
        // send the *current* answer, not both in an undefined order.
        rows.removeAll { $0.week == week }
        rows.append(ReviewReceipt(week: week, outcome: outcome.rawValue,
                                  errorCode: errorCode))
        persist(Array(rows.suffix(limit)), defaults)
    }

    /// Send everything owed. Never throws, never blocks a generation.
    ///
    /// Called from the wake paths beside `ensureProvisioned()`, which is the
    /// same rhythm the key renewal already runs on — so a device that generates
    /// reviews reports them, and a device that has stopped generating reports
    /// nothing, which is precisely the silence the desk's sweep reads.
    static func flushOwed(credential: () async -> ReceiptCredential? = defaultCredential,
                          defaults: UserDefaults = .standard,
                          session: URLSession = .shared) async {
        var rows = owed(defaults)
        guard !rows.isEmpty else { return }
        guard let credential = await credential() else { return }

        for receipt in rows {
            switch await send(receipt, as: credential, session: session) {
            case .delivered, .refused:
                rows.removeAll { $0.week == receipt.week }
            case .retryLater:
                // Stop at the first transport failure: the rest will fail the
                // same way, and hammering a desk that is already struggling is
                // how a blip becomes an outage.
                persist(rows, defaults)
                return
            }
        }
        persist(rows, defaults)
    }

    /// The default credential: the pilot id, always. The entitled branch died
    /// with the subscription (WP10) — a consumable never appears in
    /// `currentEntitlements`, so a study install never had a JWS to present
    /// here and every shipped receipt already rode the pilot id. The
    /// `.entitled` case stays in the wire vocabulary because the desk still
    /// accepts it and `ReviewReceiptTests` pins its body shape. Injected in
    /// tests so this type stays free of StoreKit, like `ProvisionedKey`.
    static func defaultCredential() async -> ReceiptCredential? {
        .pilot(id: ProvisionedKey.pilotId())
    }

    // MARK: - Transport

    /// `refused` and `delivered` both clear the debt and are deliberately
    /// distinct anyway: a test that only watched the queue drain could not tell
    /// a 202 from a 403, and "the desk accepted it" is the assertion worth
    /// making.
    enum SendResult: Equatable { case delivered, refused, retryLater }

    /// The wire body. Exactly one credential field is present, which is what the
    /// desk's `.strict()` schema refines on.
    private struct Body: Encodable {
        let week: String
        let outcome: String
        let errorCode: String?
        let jws: String?
        let pilotId: String?
    }

    static func send(_ receipt: ReviewReceipt,
                     as credential: ReceiptCredential,
                     session: URLSession = .shared) async -> SendResult {
        var req = URLRequest(url: ProvisionedKey.deskBaseURL
            .appendingPathComponent("v1/receipt"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let body = try? JSONEncoder().encode(wireBody(receipt, credential)) else {
            return .refused
        }
        req.httpBody = body

        guard let (_, resp) = try? await session.data(for: req) else { return .retryLater }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return .delivered }
        // A 4xx that is not a rate limit will not fix itself: the desk has
        // refused this receipt on its merits, and re-sending it every wake for a
        // month would be a retry loop with no exit. 429 and 5xx are the desk
        // having a moment, and those are worth keeping.
        if (400..<500).contains(status) && status != 429 {
            Log.review.notice("receipt refused (\(status, privacy: .public)) — dropping it")
            return .refused
        }
        return .retryLater
    }

    /// Built separately from `send` so a test can encode it and assert the key
    /// set without a network stub. This is the boundary the pin test guards.
    static func wireBody(_ receipt: ReviewReceipt,
                         _ credential: ReceiptCredential) -> some Encodable {
        switch credential {
        case .entitled(let jws):
            Body(week: receipt.week, outcome: receipt.outcome,
                 errorCode: receipt.errorCode, jws: jws, pilotId: nil)
        case .pilot(let id):
            Body(week: receipt.week, outcome: receipt.outcome,
                 errorCode: receipt.errorCode, jws: nil, pilotId: id)
        }
    }

    static func clear(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
    }

    private static func persist(_ rows: [ReviewReceipt], _ defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(rows) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

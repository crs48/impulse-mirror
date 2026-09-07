import Foundation
import SwiftData

/// A failure code: a **closed vocabulary** of dotted identifiers, so the ledger
/// is greppable, aggregatable, and structurally incapable of carrying content.
///
/// Adding a case is a deliberate act — that is the point. A free-form string
/// would be one careless interpolation away from leaking a reflection, and this
/// vocabulary is also what crosses the network in the operational stream (0052),
/// so its closedness is a privacy property, not a style preference.
enum FailureCode: String, Codable, CaseIterable, Sendable {
    // Weekly review (0045/0050/0051/0056)
    case reviewFetchThrew     = "review.fetch_threw"
    case reviewDigestEmpty    = "review.digest_empty"
    case reviewBelowFloor     = "review.below_floor"
    case reviewWriterThrew    = "review.writer_threw"
    case reviewSaveThrew      = "review.save_threw"
    /// The week is lost: every attempt failed and the deadline has passed
    /// (0056). The only `.error` in the vocabulary — see `severity`.
    case reviewWeekAbandoned  = "review.week_abandoned"
    // Persistence (0001)
    case dataSaveThrew        = "data.save_threw"
    case dataFetchThrew       = "data.fetch_threw"
    // Interception / bridge (0034) and web ingest (0033)
    case bridgeListenerFailed = "bridge.listener_failed"
    case webIngestThrew       = "web.ingest_threw"
    // Research contribution (0052)
    case contributeFailed     = "research.contribute_failed"
    // Catalog (0061). A tracked app's scheme did not open anything: almost
    // always a scheme that drifted with an app update, occasionally an app the
    // user uninstalled. Stays `.warning` by the default below — the app still
    // intercepted and still recorded the reach, so only the shortcut out is
    // missing. Not worth waking anyone; worth noticing on a Monday.
    case targetOpenFailed     = "target.open_failed"
    // Catalog, universal-link entries (0088). Same tap, different diagnosis:
    // `.universalLinksOnly` refuses when the app is missing OR when the user
    // has told iOS to open that domain in Safari (a long-press choice that
    // sticks forever) -- neither of which is drift, and neither of which the
    // scheme testbed can reproduce. Kept apart from `targetOpenFailed` so the
    // runbook's drift rate stays a drift rate now that a quarter of the
    // catalog opens by universal link.
    case universalLinkOpenFailed = "target.ul_open_failed"

    // App request (0065). The mail draft could not be opened, in practice a
    // device with no mail account, so the request never got composed. Detail is
    // a fixed code (`no_mail_client`), never the app name the user typed: the
    // ledger is exportable and shareable, and that name is the one thing in
    // this feature the user wrote.
    case appRequestFailed     = "app_request.failed"

    // `reviewNoClose` and `reviewRetryScheduled` were removed in 0056: both were
    // declared and never recorded by shipping code, which makes a closed
    // vocabulary a lie in a diff. Retries are now visible in `ReviewOutbox`
    // rather than as a ledger row per attempt.

    /// How loudly this failure should land in the operational stream (0056).
    ///
    /// The ledger records everything; severity decides what wakes somebody up.
    /// A lost week is the one outcome we genuinely want to be interrupted by:
    /// every other code here describes something the next wake will retry.
    var severity: FailureSeverity {
        switch self {
        case .reviewWeekAbandoned: .error
        default: .warning
        }
    }
}

/// The two levels the ledger distinguishes. Deliberately not Sentry's full
/// ladder — a vocabulary with five levels is a vocabulary where nobody agrees
/// which one to use.
enum FailureSeverity: Sendable {
    case warning
    case error
}

/// One recorded failure. Deliberately four fields — anything richer is an
/// invitation to put user content in it.
struct FailureRecord: Codable, Equatable, Identifiable {
    var at: Date
    var code: FailureCode
    /// Bounded, PII-free elaboration: a count, an HTTP status, a
    /// `ReviewError.description`. Truncated hard, lint-tested, and
    /// **transmitted** with `.operational` consent.
    var detail: String?
    var version: String

    /// The app a failure concerns, when there is one (0061). **On-device
    /// only**, and separate from `detail` for exactly that reason.
    ///
    /// `privacy.md` promises that a bug report "never contains the apps you
    /// track", and `detail` is both transmitted to the operational stream and
    /// included in `reportLines`. Putting an app there would make a published
    /// promise false and turn the stream into per-event app usage — the thing
    /// `ResearchPayload` is designed never to be. So this field exists, is
    /// never passed to `CrashReporter`, and never appears in a report; it is
    /// here so the *user* can see which app failed on their own device.
    var app: AppCode?

    var id: String { "\(at.timeIntervalSince1970)-\(code.rawValue)" }
}

/// The durable, PII-free failure ledger (0051).
///
/// Why this exists rather than `OSLogStore`: from a sandboxed app, OSLogStore can
/// only read `scope: .currentProcessIdentifier` — the *current* launch. A weekly
/// review that failed on Sunday is unreadable by Monday. Anything that must
/// survive a relaunch has to be written by us.
///
/// Why a file rather than SwiftData: several of the failures worth recording *are
/// SwiftData failing*. A ledger must not depend on the subsystem it observes —
/// the same reasoning `ReviewStore` documents for storing weeks as JSON files.
@MainActor
@Observable
final class FailureLog {
    static let shared = FailureLog()

    /// Newest first. Capped so the file cannot grow without bound.
    private(set) var records: [FailureRecord] = []
    static let cap = 200
    private static let detailCap = 200

    private let url: URL

    init(directory: URL? = nil) {
        let dir = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.url = dir.appendingPathComponent("failures.json")
        load()
    }

    /// Record a failure. Never throws — a ledger that can fail loudly is worse
    /// than one that drops a record.
    /// `app` is recorded locally and deliberately never transmitted — see
    /// `FailureRecord.app`.
    func record(_ code: FailureCode, detail: String? = nil, app: AppCode? = nil) {
        let version = Bundle.main
            .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let record = FailureRecord(at: Date(), code: code,
                                   detail: detail.map { String($0.prefix(Self.detailCap)) },
                                   version: version,
                                   app: app)
        records.insert(record, at: 0)
        if records.count > Self.cap { records.removeLast(records.count - Self.cap) }
        Log.diagnostics.error("failure \(code.rawValue, privacy: .public)")
        // The operational stream, if the user has not turned it off (0052).
        CrashReporter.shared.recordFailure(code, detail: record.detail)
        write()
    }

    /// The lines appended to a bug report — only after the user has read them.
    ///
    /// Deliberately does NOT include `record.app`: privacy.md promises a report
    /// never names the apps you track, and this is the function that builds it.
    func reportLines(limit: Int = 5) -> [String] {
        records.prefix(limit).map { r in
            "\(Self.stamp(r.at)) \(r.code.rawValue)" + (r.detail.map { " (\($0))" } ?? "")
        }
    }

    /// Drop everything. Used by the diagnostics screen and by tests.
    func clear() {
        records = []
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Files

    private func load() {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([FailureRecord].self, from: data)
        else { return }
        records = decoded
    }

    private func write() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        // If this write fails there is nowhere left to complain to; the
        // in-memory ledger still serves the current session.
        try? encoder.encode(records).write(to: url, options: .atomic)
    }

    private static func stamp(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: date)
    }
}

extension ModelContext {
    /// `save()`, recording a failure code instead of discarding the error (0051).
    ///
    /// This replaces `try? ctx.save()` on the write paths that matter — a
    /// reflection, a reach, a tracked target. The
    /// app's dominant error-handling idiom was *discard*, which meant it could not
    /// tell you whether it had persisted your reflection, and no mechanism existed
    /// by which it ever could.
    ///
    /// Deliberately non-throwing: these call sites are SwiftUI actions where there
    /// is nothing useful to do about a failed save in the moment, and making them
    /// all `throws` would just relocate the `try?`. What changes is that the
    /// failure is now *knowable* — in the ledger, in the diagnostics screen, and in
    /// a bug report.
    ///
    /// `site` is a source identifier (`#function`), never user content.
    @MainActor
    func saveRecordingFailure(_ site: String = #function) {
        do {
            try save()
        } catch {
            Log.data.error("save failed at \(site, privacy: .public)")
            FailureLog.shared.record(.dataSaveThrew, detail: site)
        }
    }
}

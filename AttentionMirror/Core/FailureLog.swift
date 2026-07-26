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
    // Weekly review (0045/0050/0051)
    case reviewNoClose        = "review.no_close"
    case reviewFetchThrew     = "review.fetch_threw"
    case reviewDigestEmpty    = "review.digest_empty"
    case reviewBelowFloor     = "review.below_floor"
    case reviewWriterThrew    = "review.writer_threw"
    case reviewSaveThrew      = "review.save_threw"
    case reviewRetryScheduled = "review.retry_scheduled"
    // Persistence (0001)
    case dataSaveThrew        = "data.save_threw"
    case dataFetchThrew       = "data.fetch_threw"
    // Interception / bridge (0034) and web ingest (0033)
    case bridgeListenerFailed = "bridge.listener_failed"
    case webIngestThrew       = "web.ingest_threw"
    // Research contribution (0052)
    case contributeFailed     = "research.contribute_failed"
}

/// One recorded failure. Deliberately four fields — anything richer is an
/// invitation to put user content in it.
struct FailureRecord: Codable, Equatable, Identifiable {
    var at: Date
    var code: FailureCode
    /// Bounded, PII-free elaboration: a count, an HTTP status, a
    /// `ReviewError.description`. Truncated hard, and lint-tested.
    var detail: String?
    var version: String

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
    func record(_ code: FailureCode, detail: String? = nil) {
        let version = Bundle.main
            .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let record = FailureRecord(at: Date(), code: code,
                                   detail: detail.map { String($0.prefix(Self.detailCap)) },
                                   version: version)
        records.insert(record, at: 0)
        if records.count > Self.cap { records.removeLast(records.count - Self.cap) }
        Log.diagnostics.error("failure \(code.rawValue, privacy: .public)")
        // The operational stream, if the user has not turned it off (0052).
        CrashReporter.shared.recordFailure(code, detail: record.detail)
        write()
    }

    /// The lines appended to a bug report — only after the user has read them.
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
    /// reflection, an attempt's outcome, a journal entry, a tracked target. The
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

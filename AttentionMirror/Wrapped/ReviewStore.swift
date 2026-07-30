import Foundation
import Observation

/// One generated week, kept (0045 — the minimal 0042 slice): the digest it was
/// written from, the review (with its card slots), and who wrote it. The
/// five-field review stays the canonical record; the deck re-derives from
/// digest + review on render, so stored weeks survive card-contract changes.
struct StoredReview: Codable, Equatable, Identifiable {
    var weekEnding: String        // "2026-07-19", the file's name and identity
    var generatedAt: Date
    var writer: String            // "template" today; a model id when AI ships
    var digest: WeeklyDigest
    var review: WeeklyReview
    var viewedAt: Date?

    var id: String { weekEnding }
}

/// JSON-file persistence for weekly reviews, one file per week in Application
/// Support. Deliberately not SwiftData: a review is an immutable artifact of
/// its week, not a live row — and the 0042 history layer will want to read
/// these files as documents.
@MainActor
@Observable
final class ReviewStore {
    static let shared = ReviewStore()

    private(set) var reviews: [StoredReview] = []   // newest week first

    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WeeklyReviews", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory,
                                                 withIntermediateDirectories: true)
        load()
    }

    var latest: StoredReview? { reviews.first }
    var hasUnviewed: Bool { reviews.contains { $0.viewedAt == nil } }

    func review(for weekEnding: String) -> StoredReview? {
        reviews.first { $0.weekEnding == weekEnding }
    }

    /// The stored review immediately before `weekEnding` — the source for the
    /// digest's `lastHeadline` repetition guard (0042).
    func headlineBefore(_ weekEnding: String) -> String? {
        reviews.first { $0.weekEnding < weekEnding }?.review.headline
    }

    /// Persist a week. **Throws** (0051): the pre-0051 `write` swallowed its error,
    /// so a review could be generated correctly, fail to reach disk, and be lost
    /// permanently — the caller had latched the week either way. The generation
    /// path now treats a failed write as a retryable failure.
    func save(_ review: StoredReview) throws {
        reviews.removeAll { $0.weekEnding == review.weekEnding }
        reviews.append(review)
        reviews.sort { $0.weekEnding > $1.weekEnding }
        try write(review)
    }

    /// Marking a week read is not worth failing a UI interaction over: the review
    /// itself is already safe on disk, and the worst case is the "unviewed" dot
    /// reappearing. Recorded rather than thrown.
    func markViewed(_ weekEnding: String) {
        guard var stored = review(for: weekEnding), stored.viewedAt == nil else { return }
        stored.viewedAt = Date()
        do {
            try save(stored)
        } catch {
            FailureLog.shared.record(.reviewSaveThrew, detail: "markViewed")
        }
    }

    #if DEBUG
    /// Throw away a stored week so it can be generated again (0053).
    ///
    /// `WeeklyReviewCoordinator.forgetConsideredWeek()` clears the *latch*, but
    /// `generateIfDue` also refuses when a review already exists on disk — so
    /// forgetting the latch alone regenerates nothing, and the debug affordances
    /// silently re-present the review they wrote last time. That is exactly how
    /// a run with a working desk key produced a template carousel: the week had
    /// been written before the key existed, and nothing would ever replace it.
    func forget(_ weekEnding: String) {
        try? FileManager.default.removeItem(at: url(for: weekEnding))
        load()
    }
    #endif

    // MARK: - Files

    private func url(for weekEnding: String) -> URL {
        directory.appendingPathComponent("\(weekEnding).json")
    }

    /// True when the week exists on disk at all, decodable or not. The
    /// generation guard uses this instead of `review(for:) != nil` so a file
    /// that failed to READ or DECODE is never regenerated over (0054 review,
    /// pass 2 — the latch alone protected that only until defaults were lost).
    func weekExists(_ weekEnding: String) -> Bool {
        review(for: weekEnding) != nil
            || FileManager.default.fileExists(atPath: url(for: weekEnding).path)
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        reviews = files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> StoredReview? in
                // A failed READ keeps the file: transient I/O (data protection
                // during a background wake, a restore in flight) must never cost
                // the history. A read that fails to DECODE is skipped, not
                // deleted (a downgrade should not eat newer files).
                guard let data = try? Data(contentsOf: url) else { return nil }
                // But a PRE-0054 artifact is deleted outright (Ananta: no
                // remnants — the opens era does not get preserved, quoted, or
                // rendered anywhere).
                if Self.isPreZeroFiftyFour(data) {
                    try? FileManager.default.removeItem(at: url)
                    // Unlatch the purged week (0054 audit): its reaches survived
                    // migration, so an honest 0054-era review can be generated in
                    // its place — otherwise the week reads as "not enough logged".
                    let week = url.deletingPathExtension().lastPathComponent
                    WeeklyReviewCoordinator.unlatch(week)
                    return nil
                }
                return try? JSONDecoder().decode(StoredReview.self, from: data)
            }
            .sorted { $0.weekEnding > $1.weekEnding }
    }

    /// The pre-0054 tell, read STRUCTURALLY rather than as a byte scan (0054
    /// review): every file of that era carried an `opens` count on each digest
    /// app, or a `walkedAway` card slot, and nothing has written either since.
    /// Both checks look at positions the user cannot author — a dictionary KEY,
    /// and the value of a `kind` field — so a reflection, a headline, or an app
    /// named "opens" can never be mistaken for the old era. A file that will
    /// not parse at all is not claimed to be pre-0054; it falls through to the
    /// decoder, which skips it without deleting.
    private static func isPreZeroFiftyFour(_ data: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return false }

        func scan(_ node: Any) -> Bool {
            if let dict = node as? [String: Any] {
                if dict.keys.contains("opens") { return true }
                if dict["kind"] as? String == "walkedAway" { return true }
                return dict.values.contains(where: scan)
            }
            if let array = node as? [Any] { return array.contains(where: scan) }
            return false
        }
        return scan(root)
    }

    private func write(_ review: StoredReview) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(review).write(to: url(for: review.weekEnding),
                                         options: .atomic)
    }
}

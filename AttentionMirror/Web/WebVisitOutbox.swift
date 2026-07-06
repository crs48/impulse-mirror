import Foundation

/// The visits outbox (0033): duration slices flushed by the content script,
/// appended by the Safari extension handler as JSONL in the App Group
/// container, drained by the app into stitched `WebVisit` rows on foreground.
///
/// JSONL + `NSFileCoordinator` because the handler process and the app can
/// write/drain concurrently; appends are small and independent, so a corrupt
/// or half-written line degrades to one lost slice, never a lost file.
///
/// Slice shape: `{ruleId, secs, at (epoch of flush), tab (per-tab nonce),
/// kind ("hidden"|"pagehide"|"heartbeat"|"proceeded"|"putdown")}`.
/// No URLs — the rule id is all the app needs, and it keeps the outbox free
/// of browsing detail beyond what the user chose to track.
enum WebVisitOutbox {
    static let filename = "web-visits.jsonl"

    struct Slice {
        let ruleId: UUID
        let secs: Double
        let at: Date            // when the slice was flushed (its *end*)
        let tab: String         // per-tab nonce, so overlapping tabs can be merged
        let kind: String
    }

    static var fileURL: URL? {
        AppGroup.containerURL?.appendingPathComponent(filename)
    }

    static func append(_ payload: [String: Any], fileURL: URL? = fileURL) {
        guard let url = fileURL,
              JSONSerialization.isValidJSONObject(payload),
              var data = try? JSONSerialization.data(withJSONObject: payload)
        else { return }
        data.append(0x0A)   // newline

        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: [], error: nil) { url in
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url)
            }
        }
    }

    /// Read every well-formed slice and truncate the file — one drain per
    /// app-foreground. Malformed lines are skipped, not fatal.
    static func drain(fileURL: URL? = fileURL) -> [Slice] {
        guard let url = fileURL else { return [] }
        var raw: Data?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: [], error: nil) { url in
            raw = try? Data(contentsOf: url)
            try? FileManager.default.removeItem(at: url)
        }
        guard let raw, !raw.isEmpty, let text = String(data: raw, encoding: .utf8) else { return [] }

        return text.split(separator: "\n").compactMap { line in
            guard let data = line.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let idString = dict["ruleId"] as? String,
                  let ruleId = UUID(uuidString: idString),
                  let secs = dict["secs"] as? Double, secs > 0
            else { return nil }
            return Slice(ruleId: ruleId,
                         secs: secs,
                         at: Date(timeIntervalSince1970: dict["at"] as? Double ?? 0),
                         tab: dict["tab"] as? String ?? "",
                         kind: dict["kind"] as? String ?? "hidden")
        }
    }
}

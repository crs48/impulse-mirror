import Foundation
import SwiftData

/// Builds a digest from this device's SwiftData (0041): real counts via the
/// MirrorStats counting boundary and the real reach log, which carries the
/// user's own words verbatim. Promoted out of DEBUG for 0045: the weekly
/// close-out feeds it to the on-device TemplateWriter, which never leaves the
/// phone; the ship-time consent gates (0038 Stage 4) still stand between this
/// and any release-build *network* writer.
enum RealWeekDigest {
    /// Build the week, or return `nil` for a week that genuinely has no reaches.
    ///
    /// **Throws** when the store itself fails (0051). The pre-0051 code wrote
    /// `(try? ctx.fetch(…)) ?? []`, which made a thrown fetch indistinguishable
    /// from an empty week — one is the correct answer, the other is data loss, and
    /// the caller latched the week for both. Now `nil` means "correctly nothing"
    /// and a throw means "ask again later".
    @MainActor
    static func build(ctx: ModelContext, now: Date = Date()) throws -> WeeklyDigest? {
        let cal = Calendar.current
        let weekStart = cal.date(byAdding: .day, value: -7, to: now)!
        let priorStart = cal.date(byAdding: .day, value: -14, to: now)!

        let fetched = try ctx.fetch(FetchDescriptor<Reach>())
        // Only reaches that belong to a live app go to the writer (0066 review
        // fix). With the web surface parked, a reflection written against a site
        // has no mirror to be read in and no screen that can delete it —
        // `JournalsListView.delete` is the only path that erases reflection text,
        // and it is scoped to a `Target`. Words the user can neither see nor
        // remove must not keep going to the AI provider every week.
        //
        // The test is the corpus's, deliberately (`ResearchPayload`): a nil
        // target is excluded as well as a set webTarget, because unknown
        // provenance is not a licence to include. Same principle, same wire, so
        // the two outbound paths agree rather than nearly agreeing.
        //
        // These reaches stay in the store and stop leaving the device. Caveat
        // for whoever un-parks web: this restores future weeks only. A week that
        // the parked build already settled as silent is terminal — see
        // `WeeklyReviewCoordinator`'s `outbox.settle` — and will not regenerate.
        //
        // 0074 — and a *removed* app's reaches, for the reason directly above.
        // After a removal the home hides the row and the mirror is the only door
        // to the journal, so its words are words the user can neither see nor
        // remove: the same test, applied to the same principle. This is
        // prevention rather than cure — a week already written keeps whatever it
        // captured — but it freezes the exposure at the moment of removal
        // instead of letting it grow.
        let all = fetched.filter { $0.webTarget == nil && $0.target?.isTracked == true }
        // The one counting boundary (0035). (The per-reach sensitive filter left
        // with the flag — 0054 went flat; the review sits behind the app lock.)
        let reaches = MirrorStats.reaches(all)
        // Both windows are half-open, ending at `now` (0054 review). Generation
        // runs at the first app-open AFTER the week closes, so an unbounded
        // current window would sweep in reaches that belong to the week already
        // underway — counting them twice across consecutive reviews, and
        // disagreeing with the corpus contribution, which is bounded here too.
        let thisWeek = reaches.filter { $0.at >= weekStart && $0.at < now }
        let prior = reaches.filter { $0.at >= priorStart && $0.at < weekStart }
        guard !thisWeek.isEmpty else { return nil }

        // 0075 — which apps we were actually watching for the whole prior
        // window. Without this the comparison below invents a baseline; see
        // `appWeeks`.
        let priorWindow = DateInterval(start: priorStart, end: weekStart)
        // Deduped by target id, not by putting `Target` in a Set: a SwiftData
        // model is not Hashable, and grouping by display name first would merge
        // two apps that happen to share one.
        var byId: [UUID: Target] = [:]
        for reach in thisWeek { if let t = reach.target { byId[t.id] = t } }
        let observedLastWeek = Set(byId.values
            .filter { $0.fullyObserved(priorWindow) }
            .map(\.displayName))
        let apps = appWeeks(thisWeek: thisWeek, prior: prior, firstWeek: prior.isEmpty,
                            observedLastWeek: observedLastWeek)
        let ordered = thisWeek.sorted { $0.at < $1.at }
        return WeeklyDigest(weekEnding: dayString(now),
                            firstWeek: prior.isEmpty,
                            lastHeadline: nil,   // stored reviews arrive with 0038 Stage 3
                            apps: apps,
                            hourHistogram: histogram(thisWeek),
                            reachLog: ordered.map(logRow),
                            quotableAnswers: quotable(ordered))
    }

    // MARK: - Layers

    private static func appName(_ r: Reach) -> String {
        r.target?.displayName ?? r.webTarget?.displayName ?? "an app"
    }

    /// "Mon | 9:12pm | Instagram | bored" — day, time, app, the user's words (0054:
    /// no outcome column; whether a reach opened is not tracked).
    ///
    /// The words are carried WHOLE and VERBATIM (0055, Ananta): not clipped,
    /// and not lowercased. This log is now the only copy — the separate
    /// transcripts layer held the same sentences a second time, which cost
    /// tokens to say nothing new. Size is bounded by `DigestDocument.maxLogRows`.
    private static func logRow(_ r: Reach) -> String {
        let day = format(r.at, "EEE")
        let time = format(r.at, "h:mma").lowercased()
        return "\(day) | \(time) | \(appName(r)) | \(rowWords(r.reflection ?? "no reason given"))"
    }

    /// A reflection flattened to one table cell. A row is one line in a
    /// markdown table, so the two characters that would break it — the column
    /// separator and any newline the user typed or dictated — are the only
    /// edits made to what they said.
    ///
    /// Shared with `quotable` (0071) so a quote is byte-identical to the log
    /// row it came from. Reading them back through two different
    /// normalisations would let a card quote a string that appears nowhere in
    /// the document the model was given.
    private static func rowWords(_ text: String) -> String {
        text.replacingOccurrences(of: " | ", with: " / ")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// The subset of the log's answers the `ownWords` card may quote verbatim
    /// (0071): everything except the sentences the guided drawer composed and
    /// the user saved untouched (`InputMethod.buttons`). A reach they typed
    /// into afterwards is `mixed` and belongs here — they made it theirs.
    ///
    /// Deliberately built from the same ordered rows `reachLog` is, and with
    /// the same "no words is not an answer" test `WeeklyDigest.loggedAnswers`
    /// applies, so the two lists mean the same thing about the same week.
    private static func quotable(_ ordered: [Reach]) -> [String] {
        ordered.compactMap { r in
            guard r.inputKind != .buttons, let text = r.reflection else { return nil }
            let words = rowWords(text)
            return words.isEmpty ? nil : words
        }
    }

    /// `observedLastWeek` names the apps that were tracked for the WHOLE prior
    /// window (0075). An app outside it gets no comparison at all.
    ///
    /// Before this, the baseline was `priorCounts[name] ?? 0`, so an app the
    /// user was not tracking last week was described to the writer as
    /// **"up from 0 last week"** — a trend invented out of an absence, which
    /// then reached the user as prose in their review. 0 was never measured.
    private static func appWeeks(thisWeek: [Reach], prior: [Reach],
                                 firstWeek: Bool,
                                 observedLastWeek: Set<String>) -> [WeeklyDigest.AppWeek] {
        let groups = Dictionary(grouping: thisWeek, by: appName)
        let priorCounts = Dictionary(grouping: prior, by: appName).mapValues(\.count)
        return groups.map { name, rows -> WeeklyDigest.AppWeek in
            let reachCount = rows.count
            var comparison: String?
            if !firstWeek, observedLastWeek.contains(name) {
                let before = priorCounts[name] ?? 0
                comparison = reachCount > before ? "\(reachCount) reaches, up from \(before) last week"
                           : reachCount < before ? "\(reachCount) reaches, down from \(before) last week"
                           : "\(reachCount) reaches, same as last week"
            }
            let hours = rows.map { Calendar.current.component(.hour, from: $0.at) }
            return WeeklyDigest.AppWeek(app: name, reaches: reachCount,
                                        comparison: comparison,
                                        peakHour: mode(hours))
        }
        .sorted { $0.reaches > $1.reaches }
    }

    private static func histogram(_ rows: [Reach]) -> [Int] {
        var buckets = Array(repeating: 0, count: 24)
        for r in rows { buckets[Calendar.current.component(.hour, from: r.at)] += 1 }
        return buckets
    }

    // MARK: - Small helpers

    private static func mode<T: Hashable>(_ values: [T]) -> T? {
        Dictionary(grouping: values, by: { $0 }).max { $0.value.count < $1.value.count }?.key
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let df = DateFormatter()
        df.dateFormat = pattern
        return df.string(from: date)
    }

    private static func dayString(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}

import SwiftUI
import SwiftData
import Charts

/// The mirror (0005): the git-open-log heatmap, attempts-vs-confirmed-opens counts, and a
/// per-reason breakdown aggregated on canonical reasons (0003) with sparklines.
/// Data-first, neutral. Computed reactively from the attempt query.
struct MirrorView: View {
    let target: Target

    @Environment(\.modelContext) private var ctx
    @Query private var allAttempts: [Attempt]
    @Query private var harnessSessions: [HarnessSession]
    @Query private var userTurns: [ChatMessage]   // the user's side of the chat, newest first
    @State private var unlocked = false
    /// Which reason rows have their trend line showing.
    @State private var expandedReasons: Set<String> = []

    init(target: Target) {
        self.target = target
        let id = target.id
        _allAttempts = Query(filter: #Predicate { $0.target?.id == id })
        _harnessSessions = Query(filter: #Predicate { $0.targetId == id })
        _userTurns = Query(filter: #Predicate<ChatMessage> { $0.targetId == id && $0.role == "user" },
                           sort: [SortDescriptor(\ChatMessage.createdAt, order: .reverse)])
    }

    // MARK: derived

    /// The substrate for every statistic on this page: attempts that count as a
    /// reach for the app. `isCountedReach` (Attempt.swift) is the rule — it exists
    /// to keep manual journaling sessions started from this very screen (0035) from
    /// inflating the numbers they sit next to.
    private var reaches: [Attempt] { allAttempts.filter(\.isCountedReach) }

    /// The reach is what we study: every counted attempt for this app, whether or
    /// not it ended in a confirmed open. Split today vs all time so a single day
    /// reads in context of the whole history.
    private var attemptsAllTime: Int { reaches.count }
    private var attemptsToday: Int {
        let dayStart = Calendar.current.startOfDay(for: Date())
        return reaches.filter { $0.startedAt >= dayStart }.count
    }

    /// One bucket per reason, over **every** attempt (not just confirmed opens), so the
    /// breakdown adds up to the attempts count. Attempts that never captured a reason —
    /// silent paused/cooldown pass-throughs (0035), and reflections closed before
    /// answering — get their own bucket rather than being folded into "Something else"
    /// (which is a reason the user actually picked).
    private struct ReasonBucket: Identifiable {
        let key: String?          // nil = no reason was recorded
        let label: String
        let count: Int
        var id: String { key ?? "\u{0000}none" }
    }

    private static let noReasonLabel = "No reason recorded"

    private var reasonBuckets: [ReasonBucket] {
        Dictionary(grouping: reaches, by: { $0.canonicalKey })
            .map { key, rows in
                ReasonBucket(key: key,
                             label: key.map { CanonicalReason.named($0).label } ?? Self.noReasonLabel,
                             count: rows.count)
            }
            .sorted { $0.count > $1.count }
    }

    // MARK: trend (are you reaching more or less lately?)

    private struct DayPoint: Identifiable {
        let day: Date
        let count: Int
        let isThisWeek: Bool     // shades the bar, so the two compared weeks are visible
        var id: Date { day }
    }

    private var weekStart: Date? {
        Calendar.current.date(byAdding: .day, value: -6,
                              to: Calendar.current.startOfDay(for: Date()))
    }

    private var priorWeekStart: Date? {
        Calendar.current.date(byAdding: .day, value: -13,
                              to: Calendar.current.startOfDay(for: Date()))
    }

    /// Daily attempt counts, oldest → newest, including days with none (so the bars
    /// show the gaps rather than silently compressing them).
    private func dailyAttempts(lastDays days: Int) -> [DayPoint] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: reaches, by: { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        let thisWeekStart = weekStart ?? today
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayPoint(day: day,
                            count: (byDay[day] ?? []).count,
                            isThisWeek: day >= thisWeekStart)
        }
    }

    /// This week (the last 7 days, today included) against the 7 days before it.
    private var weekOverWeek: (thisWeek: Int, previous: Int) {
        guard let weekStart, let priorWeekStart else { return (0, 0) }
        let thisWeek = reaches.filter { $0.startedAt >= weekStart }.count
        let previous = reaches.filter { $0.startedAt >= priorWeekStart && $0.startedAt < weekStart }.count
        return (thisWeek, previous)
    }

    /// True only when history actually spans the whole prior week. Without this, a user
    /// two days into tracking gets "110% more than the week before" because the earlier
    /// week is mostly days that hadn't happened yet: a comparison against nothing.
    private var hasFullPriorWeek: Bool {
        guard let priorWeekStart,
              let earliest = reaches.map(\.startedAt).min() else { return false }
        return earliest <= priorWeekStart
    }

    /// The trend caption, written as a sentence in the same voice as the headline. States
    /// both totals so the claim is checkable against the bars, and refuses to compute a
    /// percentage until there's a full week to compare against.
    private var trendNote: String {
        let (now, before) = weekOverWeek
        let app = target.displayName
        guard hasFullPriorWeek, before > 0 else {
            return "You tried to open \(app) \(times(now)) this week. Not enough history yet to compare it with the week before."
        }
        let delta = now - before
        guard delta != 0 else {
            return "You tried to open \(app) \(times(now)) this week, the same as the week before."
        }
        let pct = Int((Double(abs(delta)) / Double(before) * 100).rounded())
        let direction = delta < 0 ? "down" : "up"
        return "You tried to open \(app) \(times(now)) this week, \(direction) \(pct)% from \(before) the week before."
    }

    /// "once" / "12 times" — so a sentence never reads "1 times".
    private func times(_ count: Int) -> String {
        count == 1 ? "once" : "\(count) times"
    }

    // MARK: when (the trigger window)

    private struct HourPoint: Identifiable {
        let hour: Int
        let count: Int
        var id: Int { hour }
    }

    private var byHour: [HourPoint] {
        let cal = Calendar.current
        var counts = [Int](repeating: 0, count: 24)
        for a in reaches {
            counts[cal.component(.hour, from: a.startedAt)] += 1
        }
        return counts.enumerated().map { HourPoint(hour: $0.offset, count: $0.element) }
    }

    /// The heaviest 3-hour window (wrapping past midnight), as a caption. This is the
    /// insight the chart exists for: the stretch of the day worth interrupting.
    private var peakWindowNote: String? {
        let counts = byHour.map(\.count)
        let total = counts.reduce(0, +)
        guard total > 0 else { return nil }
        var best = (start: 0, sum: -1)
        for start in 0..<24 {
            let sum = (0..<3).reduce(0) { $0 + counts[(start + $1) % 24] }
            if sum > best.sum { best = (start, sum) }
        }
        return "You reach for \(target.displayName) most often between \(hourLabel(best.start)) "
             + "and \(hourLabel((best.start + 3) % 24))."
    }

    // MARK: your words

    /// The user's own diary lines: spoken turns and typed sentences. Chip taps also
    /// land as short user text turns, but they are the "Why" section's material —
    /// here we want what the user *said*, so short text turns are skipped (a finished
    /// voice transcript of any length qualifies).
    private var recentWords: [ChatMessage] {
        Array(userTurns.lazy.filter { turn in
            if turn.kind == ChatKind.voice {
                return turn.transcriptStatus == "done" && !turn.text.isEmpty
            }
            return turn.kind == ChatKind.text && turn.text.count >= 30
        }.prefix(3))
    }

    /// Locale-aware hour label ("9 PM" or "21", depending on the user's clock).
    private func hourLabel(_ hour: Int) -> String {
        let cal = Calendar.current
        let base = cal.startOfDay(for: Date())
        let date = cal.date(byAdding: .hour, value: hour, to: base) ?? base
        return date.formatted(.dateTime.hour())
    }

    private func isExpanded(_ bucket: ReasonBucket) -> Bool {
        expandedReasons.contains(bucket.id)
    }

    private func toggle(_ bucket: ReasonBucket) {
        if expandedReasons.contains(bucket.id) {
            expandedReasons.remove(bucket.id)
        } else {
            expandedReasons.insert(bucket.id)
        }
    }

    /// This reason's share of all attempts, rounded to a whole percent.
    private func share(_ bucket: ReasonBucket) -> Int {
        guard attemptsAllTime > 0 else { return 0 }
        return Int((Double(bucket.count) / Double(attemptsAllTime) * 100).rounded())
    }

    /// 28-day daily attempt counts for one reason bucket → a sparkline series. Keyed on
    /// the canonical key (nil included), so it matches the bucket exactly.
    private func sparkSeries(for bucket: ReasonBucket) -> [Int] {
        let cal = Calendar.current
        let matching = reaches.filter { $0.canonicalKey == bucket.key }
        let byDay = Dictionary(grouping: matching, by: { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        return (0..<28).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return (byDay[day] ?? []).count
        }
    }

    // MARK: body

    var body: some View {
        Group {
            if target.isSensitive && !unlocked {
                lockScreen
            } else {
                content
            }
        }
        .navigationTitle("\(target.displayName) mirror")
        .inlineNavigationTitle()
    }

    private var lockScreen: some View {
        ContentUnavailableView {
            Label("Private", systemImage: "lock.fill")
        } description: {
            Text("This mirror is locked. Unlock with Face ID to view it.")
        } actions: {
            Button("Unlock") {
                Task { unlocked = await BiometricLock.authenticate(reason: "View your \(target.displayName) mirror") }
            }
            .buttonStyle(.borderedProminent)
        }
        .task {
            if target.isSensitive && !unlocked {
                unlocked = await BiometricLock.authenticate(reason: "View your \(target.displayName) mirror")
            }
        }
    }

    private var content: some View {
        List {
            // No header and no label: the sentence says what the number is, in the same
            // voice the chat uses ("you've reached for Reddit 13 times today").
            Section {
                Text(todayHeadline)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowBackground(Color.clear)
                    // Left-aligned with the section headers below it.
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
            }
            // The headline gets its own section so the chart below is a plain card like
            // every other one. Sharing a section drew a row separator across the card's
            // top edge, giving it a rule nothing else on the page has.
            .compatListSectionSpacing(16)

            if !reaches.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Last 14 days")
                            .font(.caption2).foregroundStyle(.secondary)

                        // The two compared weeks are shaded differently, so the caption's
                        // claim ("this week vs the week before") is visible in the bars
                        // rather than being an assertion the eye can't check.
                        Chart(dailyAttempts(lastDays: 14)) { point in
                            BarMark(
                                x: .value("Day", point.day, unit: .day),
                                y: .value("Reaches", point.count)
                            )
                            .foregroundStyle(point.isThisWeek ? Color.primary : Color.secondary.opacity(0.45))
                        }
                        // Grid lines mark OUR two windows (rolling 7-day periods ending
                        // today), not calendar weeks. Left to itself, Charts draws Sunday
                        // gridlines, which cut straight through the shaded blocks and make
                        // the chart argue with its own caption.
                        .chartXAxis {
                            AxisMarks(values: [priorWeekStart, weekStart].compactMap { $0 }) { value in
                                AxisGridLine()
                                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            }
                        }
                        .chartYAxis { AxisMarks(position: .leading) }
                        .frame(height: 120)

                        Text(trendNote)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }

            if !harnessSessions.isEmpty {
                Section("Pull-out harness") {
                    HarnessAdherenceCard(sessions: harnessSessions)
                }
            }

            if reasonBuckets.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No reflections yet",
                        systemImage: "chart.bar",
                        description: Text("Open \(target.displayName) to start building your mirror.")
                    )
                }
            } else {
                // A clean ranked list you can read at a glance; the trend line for any
                // one reason is a tap away rather than five charts competing at once.
                // The label is its own row and the trend line is a separate row inserted
                // beneath it. Growing a single row instead made the List centre the
                // still-short content in the already-tall row, so the label dropped and
                // then rode back up as the chart filled in. A row that never changes
                // size cannot move.
                Section {
                    ForEach(reasonBuckets) { item in
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) { toggle(item) }
                        } label: {
                            HStack(spacing: 8) {
                                Text(item.label)
                                    .font(.system(.callout, design: .rounded).weight(.medium))
                                    .foregroundStyle(item.key == nil ? .secondary : .primary)
                                Spacer()
                                Text("\(item.count) (\(share(item))%)")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                // Points down because it opens downward, in place. A side
                                // chevron is the language of navigation, and would promise
                                // a screen that never gets pushed.
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(isExpanded(item) ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if isExpanded(item) {
                            VStack(alignment: .leading, spacing: 4) {
                                Sparkline(values: sparkSeries(for: item), height: 36)
                                Text("Last 28 days")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    sectionHeader("Why you reach for \(target.displayName)")
                }
            }

            // After "why", because the trigger window reads best once you know the
            // reasons: a line, not bars, so the shape of the day is what you see.
            if !reaches.isEmpty {
                Section {
                    Chart(byHour) { point in
                        LineMark(
                            x: .value("Hour", point.hour),
                            y: .value("Reaches", point.count)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Color.primary)
                    }
                    .chartXAxis {
                        AxisMarks(values: [0, 6, 12, 18]) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let hour = value.as(Int.self) { Text(hourLabel(hour)) }
                            }
                        }
                    }
                    .chartYAxis { AxisMarks(position: .leading) }
                    .chartXScale(domain: 0...23)
                    .frame(height: 120)
                    .padding(.vertical, 6)

                    if let peakWindowNote {
                        Text(peakWindowNote)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    sectionHeader("When you reach for \(target.displayName)")
                }
            }

            // The qualitative layer: your own sentences, not the tallies. Sensitive
            // targets are safe here because the whole mirror sits behind Face ID.
            if !recentWords.isEmpty {
                Section {
                    ForEach(recentWords, id: \.id) { turn in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\u{201C}\(turn.text)\u{201D}")
                                .font(.system(.callout, design: .rounded))
                                .lineLimit(3)
                            Text(turn.createdAt.formatted(.relative(presentation: .named)))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                    NavigationLink {
                        JournalsListView()
                    } label: {
                        Text("See all journal entries")
                            .font(.system(.callout, design: .rounded))
                            .foregroundStyle(Color.accentColor)
                    }
                } header: {
                    sectionHeader("In your words")
                }
            }
        }
        // The headline is the page's opening line, so it shouldn't start halfway down
        // the screen: drop the List's default top inset and let it sit under the title.
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle("\(target.displayName) mirror")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .compatTopBarTrailing) {
                // A deliberate reflection from the reporting view (0035), with the
                // system's compose glyph: this writes a new entry, it doesn't add a
                // thing to a list. Its session logs with Surface.manual, so it only
                // enters the reach counts if the user actually continues on to the
                // app (Attempt.isCountedReach).
                Button {
                    ReflectionRouter.shared.begin(targetId: target.id, surface: Surface.manual)
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("New reflection")
            }
        }
    }

    /// Section headers: dark and rounded rather than the default faint grey caps, so the
    /// page has real anchors to scan by instead of three washed-out labels.
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(.headline, design: .rounded).weight(.semibold))
            // An explicit Color, not the hierarchical `.primary`: inside a List header
            // the hierarchy resolves against the header's own secondary style, so
            // `.foregroundStyle(.primary)` still comes out grey.
            .foregroundStyle(Color.primary)
            .textCase(nil)
            .padding(.bottom, 2)
    }

    /// The screen's opening line. A sentence rather than a labelled figure, so nothing
    /// has to explain what the number counts.
    private var todayHeadline: String {
        guard attemptsToday > 0 else {
            return "You haven't reached for \(target.displayName) today."
        }
        return "You reached for \(target.displayName) \(times(attemptsToday)) today."
    }
}

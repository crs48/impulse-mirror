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
    @State private var unlocked = false

    init(target: Target) {
        self.target = target
        let id = target.id
        _allAttempts = Query(filter: #Predicate { $0.target?.id == id })
        _harnessSessions = Query(filter: #Predicate { $0.targetId == id })
    }

    // MARK: derived

    /// The reach is what we study: every logged attempt for this app, whether or not
    /// it ended in a confirmed open. Split today vs all time so a single day reads in
    /// context of the whole history.
    private var attemptsAllTime: Int { allAttempts.count }
    private var attemptsToday: Int {
        let dayStart = Calendar.current.startOfDay(for: Date())
        return allAttempts.filter { $0.startedAt >= dayStart }.count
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
        Dictionary(grouping: allAttempts, by: { $0.canonicalKey })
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
        let byDay = Dictionary(grouping: allAttempts, by: { cal.startOfDay(for: $0.startedAt) })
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
        let thisWeek = allAttempts.filter { $0.startedAt >= weekStart }.count
        let previous = allAttempts.filter { $0.startedAt >= priorWeekStart && $0.startedAt < weekStart }.count
        return (thisWeek, previous)
    }

    /// True only when history actually spans the whole prior week. Without this, a user
    /// two days into tracking gets "110% more than the week before" because the earlier
    /// week is mostly days that hadn't happened yet: a comparison against nothing.
    private var hasFullPriorWeek: Bool {
        guard let priorWeekStart,
              let earliest = allAttempts.map(\.startedAt).min() else { return false }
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
        for a in allAttempts {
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
        let pct = Int((Double(best.sum) / Double(total) * 100).rounded())
        return "You reach for \(target.displayName) most often between \(hourLabel(best.start)) "
             + "and \(hourLabel((best.start + 3) % 24)). That's \(pct)% of the time."
    }

    /// Locale-aware hour label ("9 PM" or "21", depending on the user's clock).
    private func hourLabel(_ hour: Int) -> String {
        let cal = Calendar.current
        let base = cal.startOfDay(for: Date())
        let date = cal.date(byAdding: .hour, value: hour, to: base) ?? base
        return date.formatted(.dateTime.hour())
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
        let matching = allAttempts.filter { $0.canonicalKey == bucket.key }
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
            .listSectionSpacing(16)

            if !allAttempts.isEmpty {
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
                Section {
                    ForEach(reasonBuckets) { item in
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 4) {
                                Sparkline(values: sparkSeries(for: item), height: 36)
                                Text("Last 28 days")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        } label: {
                            HStack {
                                Text(item.label)
                                    .font(.system(.callout, design: .rounded).weight(.medium))
                                    .foregroundStyle(item.key == nil ? .secondary : .primary)
                                Spacer()
                                Text("\(item.count) (\(share(item))%)")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        // A down chevron that flips up when open: this expands in place,
                        // it doesn't navigate anywhere, so a side chevron reads as a lie.
                        .disclosureGroupStyle(ExpandDownStyle())
                    }
                } header: {
                    sectionHeader("Why you reach for \(target.displayName)")
                }
            }

            // After "why", because the trigger window reads best once you know the
            // reasons: a line, not bars, so the shape of the day is what you see.
            if !allAttempts.isEmpty {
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
        }
        // The headline is the page's opening line, so it shouldn't start halfway down
        // the screen: drop the List's default top inset and let it sit under the title.
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle("\(target.displayName) mirror")
        .inlineNavigationTitle()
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

/// A disclosure row that says what it does: the chevron points **down** (this opens
/// downward, in place) and flips up when open. SwiftUI's default points sideways, which
/// is the language of navigation, so it promises a screen it never pushes.
///
/// The reveal animates a **measured height** rather than inserting the content with an
/// `if`. A List won't animate a row that suddenly gains a subview, so the row snapped to
/// its new size and everything below it jumped; growing an explicit height is something
/// SwiftUI can interpolate, so the row (and the page under it) slides instead.
private struct ExpandDownStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: Configuration
        /// Natural height of the disclosed content, measured once while it is laid out.
        @State private var contentHeight: CGFloat = 0

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        configuration.isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        configuration.label
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(configuration.isExpanded ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                configuration.content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Lay out at the content's ideal height even while the frame below
                    // proposes 0, or the collapsed row would measure itself as nothing
                    // and then "expand" to nothing.
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        if $0 > 0 { contentHeight = $0 }
                    }
                    // nil height (natural size) if the measurement never lands, so a
                    // failed measure costs the animation, never the content itself.
                    .frame(height: height(for: configuration), alignment: .top)
                    .opacity(configuration.isExpanded ? 1 : 0)
                    .clipped()
                    .accessibilityHidden(!configuration.isExpanded)
            }
        }

        private func height(for configuration: Configuration) -> CGFloat? {
            guard configuration.isExpanded else { return 0 }
            return contentHeight > 0 ? contentHeight : nil
        }
    }
}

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
        var id: Date { day }
    }

    /// Daily attempt counts, oldest → newest, including days with none (so the bars
    /// show the gaps rather than silently compressing them).
    private func dailyAttempts(lastDays days: Int) -> [DayPoint] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: allAttempts, by: { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayPoint(day: day, count: (byDay[day] ?? []).count)
        }
    }

    /// This week (the last 7 days, today included) against the 7 days before it.
    private var weekOverWeek: (thisWeek: Int, previous: Int) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let weekStart = cal.date(byAdding: .day, value: -6, to: today),
              let priorStart = cal.date(byAdding: .day, value: -13, to: today)
        else { return (0, 0) }
        let thisWeek = allAttempts.filter { $0.startedAt >= weekStart }.count
        let previous = allAttempts.filter { $0.startedAt >= priorStart && $0.startedAt < weekStart }.count
        return (thisWeek, previous)
    }

    /// Plain-words comparison for the trend caption. Nil when there's no prior week to
    /// compare against, so we never invent a trend from a single week of data.
    private var trendNote: String? {
        let (now, before) = weekOverWeek
        guard before > 0 else { return nil }
        let delta = now - before
        if delta == 0 { return "Same as the week before (\(before))." }
        let pct = Int((Double(abs(delta)) / Double(before) * 100).rounded())
        let direction = delta < 0 ? "fewer" : "more"
        return "\(abs(delta)) \(direction) than the week before (\(pct)%)."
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
        return "Most often \(hourLabel(best.start)) to \(hourLabel((best.start + 3) % 24)), \(pct)% of your reaches."
    }

    /// Locale-aware hour label ("9 PM" or "21", depending on the user's clock).
    private func hourLabel(_ hour: Int) -> String {
        let cal = Calendar.current
        let base = cal.startOfDay(for: Date())
        let date = cal.date(byAdding: .hour, value: hour, to: base) ?? base
        return date.formatted(.dateTime.hour())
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
            Section("Attempts") {
                HStack(spacing: 12) {
                    statCard("Today", attemptsToday, "sun.max")
                    statCard("All time", attemptsAllTime, "arrow.up.forward.app")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            if !allAttempts.isEmpty {
                Section("Attempts · last 14 days") {
                    Chart(dailyAttempts(lastDays: 14)) { point in
                        BarMark(
                            x: .value("Day", point.day, unit: .day),
                            y: .value("Attempts", point.count)
                        )
                        .foregroundStyle(Color.primary)
                    }
                    .chartYAxis { AxisMarks(position: .leading) }
                    .frame(height: 120)
                    .padding(.vertical, 6)

                    if let trendNote {
                        Text(trendNote)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("When you reach for \(target.displayName)") {
                    Chart(byHour) { point in
                        BarMark(
                            x: .value("Hour", point.hour),
                            y: .value("Attempts", point.count)
                        )
                        .foregroundStyle(Color.primary)
                    }
                    .chartXAxis {
                        AxisMarks(values: [0, 6, 12, 18]) { value in
                            AxisValueLabel {
                                if let hour = value.as(Int.self) { Text(hourLabel(hour)) }
                            }
                        }
                    }
                    .chartYAxis { AxisMarks(position: .leading) }
                    .frame(height: 120)
                    .padding(.vertical, 6)

                    if let peakWindowNote {
                        Text(peakWindowNote)
                            .font(.caption).foregroundStyle(.secondary)
                    }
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
                Section("Why you reach for \(target.displayName)") {
                    ForEach(reasonBuckets) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.label)
                                    .font(.system(.callout, design: .rounded).weight(.medium))
                                    .foregroundStyle(item.key == nil ? .secondary : .primary)
                                Spacer()
                                Text("\(item.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Sparkline(values: sparkSeries(for: item), height: 20)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("\(target.displayName) mirror")
        .inlineNavigationTitle()
    }

    private func statCard(_ label: String, _ value: Int, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(value)")
                .font(.system(.title, design: .rounded).weight(.semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentCard()
    }
}

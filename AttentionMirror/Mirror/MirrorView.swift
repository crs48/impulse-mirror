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

    private var heatmapDays: [MirrorStats.DayCount] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: allAttempts, by: { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        return (0..<84).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let items = byDay[day] ?? []
            return MirrorStats.DayCount(day: day,
                                        opens: items.filter { Outcome.allOpens.contains($0.outcome) }.count,
                                        unconfirmed: items.filter { $0.outcome == Outcome.attempted }.count)
        }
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
                Section("Your open log · last 12 weeks") {
                    Heatmap(days: heatmapDays)
                        .padding(.vertical, 6)
                    Text("Dot size = activity · shade = opens")
                        .font(.caption2).foregroundStyle(.secondary)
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

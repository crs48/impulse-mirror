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
    @State private var ent = Entitlements.shared
    @State private var unlocked = false

    init(target: Target) {
        self.target = target
        let id = target.id
        _allAttempts = Query(filter: #Predicate { $0.target?.id == id })
    }

    // MARK: derived

    private var opened: Int { allAttempts.filter { $0.outcome == Outcome.opened }.count }
    private var attempts: Int { allAttempts.count }   // every reflection is an attempt

    /// Per-canonical-reason opened counts, descending.
    private var byCanonical: [MirrorStats.ReasonCount] {
        Dictionary(grouping: allAttempts.filter { $0.outcome == Outcome.opened },
                   by: { CanonicalReason.named($0.canonicalKey ?? "other").label })
            .map { MirrorStats.ReasonCount(label: $0.key, opens: $0.value.count) }
            .sorted { $0.opens > $1.opens }
    }

    private var heatmapDays: [MirrorStats.DayCount] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: allAttempts, by: { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        return (0..<84).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let items = byDay[day] ?? []
            return MirrorStats.DayCount(day: day,
                                        opens: items.filter { $0.outcome == Outcome.opened }.count,
                                        unconfirmed: items.filter { $0.outcome == Outcome.attempted }.count)
        }
    }

    /// 28-day daily opens for one canonical label → a sparkline series.
    private func sparkSeries(forCanonical label: String) -> [Int] {
        let cal = Calendar.current
        let matching = allAttempts.filter {
            $0.outcome == Outcome.opened && CanonicalReason.named($0.canonicalKey ?? "other").label == label
        }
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
        .navigationBarTitleDisplayMode(.inline)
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
            Section {
                HStack(spacing: 12) {
                    statCard("Attempts", attempts, "arrow.up.forward.app")
                    statCard("Opened", opened, "checkmark.circle")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            if ent.proLapsed {
                Section {
                    Label("Pro lapsed — your mirror is read-only. Your history is kept.",
                          systemImage: "lock.open")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            if !ent.canViewMirror {
                Section {
                    PaywallCTA(headline: "Unlock your open log & reason trends")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            } else if !allAttempts.isEmpty {
                Section("Your open log · last 12 weeks") {
                    Heatmap(days: heatmapDays)
                        .padding(.vertical, 6)
                    Text("Dot size = activity · shade = opens")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }

            if ent.canViewMirror, byCanonical.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No reflections yet",
                        systemImage: "chart.bar",
                        description: Text("Open \(target.displayName) (or swipe it to preview) to start building your mirror.")
                    )
                }
            } else if ent.canViewMirror {
                Section("Why you open \(target.displayName)") {
                    ForEach(byCanonical) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.label).font(.system(.callout, design: .rounded).weight(.medium))
                                Spacer()
                                Text("\(item.opens)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Sparkline(values: sparkSeries(forCanonical: item.label), height: 20)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("\(target.displayName) mirror")
        .navigationBarTitleDisplayMode(.inline)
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

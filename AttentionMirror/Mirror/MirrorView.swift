import SwiftUI
import SwiftData
import Charts

/// The mirror: per-target reason breakdown (Swift Charts) + opened-vs-dismissed
/// counts (0005, minimal v0). Data-first, neutral. A full bivariate "git-open-log"
/// heatmap and sparkline buttons are deferred (0005).
struct MirrorView: View {
    let target: Target

    @Environment(\.modelContext) private var ctx
    // Re-fetch reactively so the chart updates as attempts are logged.
    @Query private var allAttempts: [Attempt]

    init(target: Target) {
        self.target = target
        let id = target.id
        _allAttempts = Query(filter: #Predicate { $0.target?.id == id })
    }

    private var byReason: [MirrorStats.ReasonCount] {
        Dictionary(grouping: allAttempts.filter { $0.outcome == Outcome.opened },
                   by: { $0.reasonLabel ?? "—" })
            .map { MirrorStats.ReasonCount(label: $0.key, opens: $0.value.count) }
            .sorted { $0.opens > $1.opens }
    }

    private var opened: Int { allAttempts.filter { $0.outcome == Outcome.opened }.count }
    private var dismissed: Int { allAttempts.filter { $0.outcome == Outcome.dismissed }.count }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    statCard("Opened", opened, "arrow.up.forward.app")
                    statCard("Backed out", dismissed, "xmark.circle")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            if byReason.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No reflections yet",
                        systemImage: "chart.bar",
                        description: Text("Open \(target.displayName) (or swipe it to preview) to start building your mirror.")
                    )
                }
            } else {
                Section("Why you open \(target.displayName)") {
                    Chart(byReason) { item in
                        BarMark(
                            x: .value("Opens", item.opens),
                            y: .value("Reason", item.label)
                        )
                        .foregroundStyle(.primary)
                        .annotation(position: .trailing) {
                            Text("\(item.opens)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: CGFloat(byReason.count) * 44 + 20)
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

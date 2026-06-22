import SwiftUI
import SwiftData

/// Shown right after the user answers "why" (a reason tap or a voice recording),
/// before they continue. Reflects their week back at them — how many times they've
/// reached for this app (every attempt, since a confirmed open isn't knowable) and
/// the reason breakdown — then lets them open it anyway or take a pause instead.
struct ReflectionStatsView: View {
    let target: Target
    var onOpen: () -> Void
    var onPause: () -> Void

    @Environment(\.modelContext) private var ctx
    @State private var weekCount = 0
    @State private var breakdown: [Row] = []

    private struct Row: Identifiable { let id = UUID(); let label: String; let count: Int }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                Spacer()
                Text("You've reached for \(target.displayName) \(weekCount) time\(weekCount == 1 ? "" : "s") this week")
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if !breakdown.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(breakdown) { row in
                            HStack {
                                Text(row.label)
                                    .font(.system(.body, design: .rounded))
                                Spacer()
                                Text("\(row.count)")
                                    .font(.system(.body, design: .rounded).weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 4)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()

            VStack(spacing: 12) {
                Button(action: onOpen) {
                    Text("Open \(target.displayName)")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)

                Button(action: onPause) {
                    Text("Take a pause")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
            }
            .padding()
        }
        .background(Color(.systemBackground))
        .task { load() }
    }

    /// Count attempts (every reflection, opened or not) in the trailing 7 days and
    /// group them by reason. Runs once on appear (a small fetch), not in `body`.
    /// Excludes the not-yet-logged current attempt, so it reflects the week *before*
    /// this decision.
    private func load() {
        let id = target.id
        guard let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) else { return }
        let recent = ((try? ctx.fetch(FetchDescriptor<Attempt>(predicate: #Predicate { $0.target?.id == id }))) ?? [])
            .filter { $0.startedAt >= weekAgo }
        weekCount = recent.count
        breakdown = Dictionary(grouping: recent, by: { $0.reasonLabel ?? "Not specified" })
            .map { Row(label: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
    }
}

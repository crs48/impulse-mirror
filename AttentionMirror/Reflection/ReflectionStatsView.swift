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
        .task { await load() }
    }

    /// Count attempts (every reflection, opened or not) in the trailing 7 days and
    /// group them by reason. Fetched on a background context (off the main actor, so
    /// it doesn't stall the screen) with the date bound in the predicate so we don't
    /// load the app's whole history. Excludes the not-yet-logged current attempt.
    private func load() async {
        let id = target.id
        guard let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) else { return }
        let container = AppDatabase.shared.container

        let result: (Int, [(String, Int)]) = await Task.detached(priority: .userInitiated) {
            let ctx = ModelContext(container)
            let recent = (try? ctx.fetch(FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.target?.id == id && $0.startedAt >= weekAgo }))) ?? []
            let grouped = Dictionary(grouping: recent, by: { $0.reasonLabel ?? "Not specified" })
                .map { ($0.key, $0.value.count) }
                .sorted { $0.1 > $1.1 }
            return (recent.count, grouped)
        }.value

        weekCount = result.0
        breakdown = result.1.map { Row(label: $0.0, count: $0.1) }
    }
}

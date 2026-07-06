import SwiftUI
import SwiftData

/// Shown right after the user answers "why" (a reason tap or a voice recording),
/// before they continue. Reflects their day back at them — how many times they've
/// reached for this app today (every attempt, since a confirmed open isn't knowable)
/// and the reason breakdown — then lets them open it anyway or take a pause instead.
struct ReflectionStatsView: View {
    let target: Target
    var onOpen: () -> Void
    var onPause: () -> Void

    @State private var todayCount = 0
    @State private var breakdown: [Row] = []
    @State private var harness = HarnessSettings.shared
    @State private var showingArm = false

    private struct Row: Identifiable { let id = UUID(); let label: String; let count: Int }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                Spacer()
                Text("You've reached for \(target.displayName) \(todayCount) time\(todayCount == 1 ? "" : "s") today")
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

                // 0029 — opt-in pull-out harness: arm a timer, then open. Only shown
                // when the user has turned the feature on in Settings.
                if harness.enabled {
                    Button { showingArm = true } label: {
                        Label("Open with a harness", systemImage: "figure.climbing")
                            .font(.system(.subheadline, design: .rounded).weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                }
            }
            .padding()
        }
        .background(Color.platformBackground)
        .task { await load() }
        .sheet(isPresented: $showingArm) {
            ArmHarnessSheet(
                appName: target.displayName,
                suggestedMinutes: harness.suggestedMinutes(for: target.id),
                onArm: { minutes in
                    HarnessScheduler.arm(target: target, minutes: minutes)
                    showingArm = false
                    onOpen()
                },
                onCancel: { showingArm = false })
        }
    }

    /// Count attempts (every reflection, opened or not) since the start of today and
    /// group them by reason. Fetched on a background context (off the main actor, so
    /// it doesn't stall the screen) with the date bound in the predicate so we don't
    /// load the app's whole history. Excludes the not-yet-logged current attempt.
    private func load() async {
        let id = target.id
        let startOfToday = Calendar.current.startOfDay(for: Date())
        let container = AppDatabase.shared.container

        let result: (Int, [(String, Int)]) = await Task.detached(priority: .userInitiated) {
            let ctx = ModelContext(container)
            let today = (try? ctx.fetch(FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.target?.id == id && $0.startedAt >= startOfToday }))) ?? []
            let grouped = Dictionary(grouping: today, by: { $0.reasonLabel ?? "Not specified" })
                .map { ($0.key, $0.value.count) }
                .sorted { $0.1 > $1.1 }
            return (today.count, grouped)
        }.value

        todayCount = result.0
        breakdown = result.1.map { Row(label: $0.0, count: $0.1) }
    }
}

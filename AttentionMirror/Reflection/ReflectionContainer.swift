import SwiftUI
import SwiftData

/// Resolves a target id (from the App Intent / deep link / preview route) into
/// a `Target` and presents `ReflectionView`. Falls back gracefully if the
/// target no longer exists.
struct ReflectionContainer: View {
    let targetId: UUID
    let startedAt: Date
    var surface: String = "appIntent"

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let target = fetchTarget() {
                ReflectionView(target: target, startedAt: startedAt, surface: surface) {
                    finish()
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "questionmark.circle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Couldn't find that app.")
                        .font(.system(.headline, design: .rounded))
                    Button("Close") { finish() }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
    }

    private func fetchTarget() -> Target? {
        var descriptor = FetchDescriptor<Target>(predicate: #Predicate { $0.id == targetId })
        descriptor.fetchLimit = 1
        return try? ctx.fetch(descriptor).first
    }

    private func finish() {
        ReflectionRouter.shared.clear()
        dismiss()
    }
}

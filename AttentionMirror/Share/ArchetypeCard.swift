import SwiftUI
import SwiftData

/// The shareable archetype card (0007) — bold black-and-white, identity-forward.
/// Rendered to an image on-device; nothing leaves the phone until the user shares.
struct ArchetypeCard: View {
    let archetype: Archetype
    let days: [MirrorStats.DayCount]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("MY ATTENTION ARCHETYPE")
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundStyle(.secondary)
            Image(systemName: archetype.symbol).font(.system(size: 52))
            Text(archetype.title)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.6)
            Text(archetype.blurb)
                .font(.system(.title3, design: .rounded))
                .foregroundStyle(.secondary)
            if !days.isEmpty {
                Heatmap(days: days).frame(height: 90)
            }
            HStack {
                Text("Most often: \(archetype.topReasonLabel)")
                Spacer()
                Text("\(archetype.totalOpens) reflections")
            }
            .font(.system(.footnote, design: .rounded))
            .foregroundStyle(.secondary)
            Text("Attention Mirror")
                .font(.system(.caption, design: .rounded).weight(.semibold))
        }
        .padding(28)
        .frame(width: 360, height: 540, alignment: .topLeading)
        .background(Color(.systemBackground))
    }
}

/// Preview + share. Renders the card to an image with `ImageRenderer` (0007).
struct ArchetypeShareView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var rendered: Image?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    let a = ArchetypeEngine.compute(in: ctx)
                    ArchetypeCard(archetype: a, days: globalDays())
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(.separator)))
                        .shadow(radius: 1)

                    if let rendered {
                        ShareLink(item: rendered, preview: .init("My Attention Archetype", image: rendered)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.horizontal)
                    }

                    Text("Generated on your device. Sensitive apps are never included.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Apps in Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .task { render() }
        }
    }

    private func globalDays() -> [MirrorStats.DayCount] {
        let cal = Calendar.current
        let attempts = ((try? ctx.fetch(FetchDescriptor<Attempt>())) ?? [])
            .filter { !($0.target?.isSensitive ?? false) }
        let byDay = Dictionary(grouping: attempts, by: { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        return (0..<84).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let items = byDay[day] ?? []
            return MirrorStats.DayCount(day: day,
                                        opens: items.filter { $0.outcome == Outcome.opened }.count,
                                        dismisses: items.filter { $0.outcome == Outcome.dismissed }.count)
        }
    }

    @MainActor
    private func render() {
        let a = ArchetypeEngine.compute(in: ctx)
        let card = ArchetypeCard(archetype: a, days: globalDays())
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        if let ui = renderer.uiImage { rendered = Image(uiImage: ui) }
    }
}

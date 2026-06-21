import SwiftUI
import SwiftData

/// A per-app recap card (0007): "you open X, mostly because Y." Bold B&W, with a
/// mini open-log. Rendered on-device; sensitive apps never reach here.
struct AppsInReviewCard: View {
    let appName: String
    let symbol: String
    let topReason: String
    let opens: Int
    let days: [MirrorStats.DayCount]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("APPS IN REVIEW")
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundStyle(.secondary)
            Label(appName, systemImage: symbol)
                .font(.system(size: 34, weight: .bold, design: .rounded))
            Text("You usually open it because…")
                .font(.system(.title3, design: .rounded))
                .foregroundStyle(.secondary)
            Text(topReason)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
            if !days.isEmpty { Heatmap(days: days).frame(height: 84) }
            Text("\(opens) reflections")
                .font(.system(.footnote, design: .rounded)).foregroundStyle(.secondary)
            Spacer()
            Text("Attention Mirror")
                .font(.system(.caption, design: .rounded).weight(.semibold))
        }
        .padding(28)
        .frame(width: 360, height: 540, alignment: .topLeading)
        .background(Color(.systemBackground))
    }
}

/// A swipeable, Spotify-Wrapped-style recap (0007): the archetype card + a card
/// per non-sensitive app, each individually shareable. All rendered on-device.
struct RecapCarouselView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var images: [Image] = []
    @State private var selection = 0

    var body: some View {
        NavigationStack {
            VStack {
                if images.isEmpty {
                    ProgressView().frame(maxHeight: .infinity)
                } else {
                    TabView(selection: $selection) {
                        ForEach(images.indices, id: \.self) { i in
                            images[i].resizable().scaledToFit().padding().tag(i)
                        }
                    }
                    .tabViewStyle(.page)
                    .onChange(of: images.count) { _, _ in selection = 0 }

                    if images.indices.contains(selection) {
                        ShareLink(item: images[selection],
                                  preview: .init("Apps in Review", image: images[selection])) {
                            Label("Share this card", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent).padding(.horizontal)
                    }
                    Text("Generated on your device. Sensitive apps are never included.")
                        .font(.caption2).foregroundStyle(.secondary).padding(.bottom, 8)
                }
            }
            .navigationTitle("Apps in Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .task { renderAll() }
        }
    }

    @MainActor
    private func renderAll() {
        guard images.isEmpty else { return }   // render once; avoid re-entry on re-appear
        var imgs: [Image] = []
        let a = ArchetypeEngine.compute(in: ctx)
        imgs.append(render(ArchetypeCard(archetype: a, days: globalDays(targetId: nil))))
        for t in shareableTargetsWithData() {
            let (reason, opens) = summary(for: t)
            imgs.append(render(AppsInReviewCard(appName: t.displayName, symbol: t.sfSymbol,
                                                topReason: reason, opens: opens,
                                                days: globalDays(targetId: t.id))))
        }
        images = imgs
    }

    @MainActor
    private func render<V: View>(_ view: V) -> Image {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage.map(Image.init(uiImage:)) ?? Image(systemName: "photo")
    }

    @MainActor
    private func shareableTargetsWithData() -> [Target] {
        let attempts = (try? ctx.fetch(FetchDescriptor<Attempt>())) ?? []
        let opensByTarget = Dictionary(grouping: attempts.filter { $0.outcome == Outcome.opened && !($0.target?.isSensitive ?? false) },
                                       by: { $0.target?.id })
        return (try? ctx.fetch(FetchDescriptor<Target>()))?
            .filter { !$0.isSensitive && (opensByTarget[$0.id]?.isEmpty == false) }
            .sorted { (opensByTarget[$0.id]?.count ?? 0) > (opensByTarget[$1.id]?.count ?? 0) }
            .prefix(4)
            .map { $0 } ?? []
    }

    @MainActor
    private func summary(for target: Target) -> (reason: String, opens: Int) {
        let opens = ((try? ctx.fetch(FetchDescriptor<Attempt>())) ?? [])
            .filter { $0.target?.id == target.id && $0.outcome == Outcome.opened }
        let top = Dictionary(grouping: opens, by: { CanonicalReason.named($0.canonicalKey ?? "other").label })
            .max { $0.value.count < $1.value.count }?.key ?? "—"
        return (top, opens.count)
    }

    @MainActor
    private func globalDays(targetId: UUID?) -> [MirrorStats.DayCount] {
        let cal = Calendar.current
        var attempts = ((try? ctx.fetch(FetchDescriptor<Attempt>())) ?? [])
            .filter { !($0.target?.isSensitive ?? false) }
        if let targetId { attempts = attempts.filter { $0.target?.id == targetId } }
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
}

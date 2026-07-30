import SwiftUI
import SwiftData

/// Home screen: the list of tracked apps. Tap one to open its mirror; add or manage
/// apps in Settings → "Apps you track" (the home toolbar carries no + : adding an app
/// is a rare setup act, not a top-level action). The empty state still offers the way
/// in, since a first-run user has nothing else to go on. Untracked apps are hidden
/// here but their data is kept in the store (0016).
struct TargetsListView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase
    // Only tracked apps show here; untracking hides the row but keeps the Target +
    // its history (manage in Settings → Apps you track) (0016).
    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var targets: [Target]

    @State private var showingAdd = false
    @State private var showingSettings = false
    @State private var exportItem: ExportItem?
    @State private var path = NavigationPath()
    // 0037 — the reflection's "see your mirror instead" routes here.
    @State private var mirrorRouter = MirrorRouter.shared

    // 0035 — the observable pause source; the banner updates on its own when a pause
    // is armed anywhere (e.g. Settings) while this view is off-screen.
    @State private var pause = PauseState.shared
    @State private var showPauseSheet = false

    // 0045 — the wrapped weekly review: stored weeks and their router.
    @State private var reviewStore = ReviewStore.shared
    @State private var wrappedRouter = WrappedReviewRouter.shared

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if targets.isEmpty {
                    // No list to blend into here, so the banner just stacks above
                    // the empty state on the plain background.
                    VStack(spacing: 0) {
                        if let until = pause.until {
                            pausedBanner(until: until)
                                .padding(.horizontal)
                                .padding(.top, 8)
                        }
                        emptyState
                    }
                } else {
                    list
                }
            }
            .navigationTitle("Attention Mirror")
            .toolbar {
                ToolbarItem(placement: .compatTopBarLeading) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .compatTopBarTrailing) {
                    // 0035 — pre-pause without triggering an interception first
                    // ("meeting in five minutes"). The word, not a zzz glyph: snooze
                    // implies the reflection comes back; this is a do-not-disturb window.
                    Button("Pause") { showPauseSheet = true }
                        .accessibilityLabel("Pause Attention Mirror")
                }
                ToolbarItem(placement: .compatBottomBar) {
                    Button {
                        // The flat app lock covers the export too (0054): the JSON
                        // holds every reflection in full.
                        Task {
                            if AppLock.shared.isActive,
                               !(await BiometricLock.authenticate(reason: "Export your reflections")) {
                                return
                            }
                            if let url = ReflectionsExport.write(ctx: ctx) { exportItem = ExportItem(url: url) }
                        }
                    } label: {
                        Label("Export data", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .sheet(isPresented: $showingAdd) {
                // Same screen as Settings → "Apps you track": toggle known apps or
                // add a custom one, so adding and managing are one consistent surface.
                // macOS (0034): the catalog of URL schemes is meaningless there —
                // pick from what's actually installed, keyed by bundle id.
                #if os(macOS)
                NavigationStack { MacAppPicker() }
                    .frame(minWidth: 440, minHeight: 480)
                #else
                NavigationStack { TrackedAppsView() }
                #endif
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .sheet(isPresented: $showPauseSheet) {
                PauseOptionsSheet { pause.pause($0) }
            }
            .sheet(item: $exportItem, onDismiss: { ReflectionsExport.cleanup() }) { item in
                ShareLink(item: item.url) {
                    Label("Share attention-mirror-export.json", systemImage: "doc.text")
                }
                .padding()
                .compatDetents([.medium])
            }
            .navigationDestination(for: UUID.self) { mirrorDestination($0) }
            // 0045 — the wrapped review cover, presented from the home row.
            .compatFullScreenCover(item: $wrappedRouter.presented) { stored in
                NavigationStack {
                    WrappedReviewView(deck: .render(digest: stored.digest, review: stored.review),
                                      digest: stored.digest,
                                      startAt: wrappedRouter.startCard,
                                      writer: stored.writer) {   // 0053, DEBUG footer
                        wrappedRouter.dismiss()
                    }
                }
            }
            // Lazy expiry: an expired timed pause drops out when the app reactivates.
            // 0045 — the client runs the clock (0038): the first foreground after
            // Sunday 6pm generates the closed week's review.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    pause.refresh()
                    // 0050 — the foreground is still a wake source, and every
                    // foreground re-arms the pre-warm for the next close.
                    Task {
                        // 0053 — the resolver, not a default: the model writer
                        // when a usable desk key is cached, and nothing
                        // otherwise. 0056 — renew first (a no-op outside the
                        // window), and a week nobody can write is recorded as
                        // failed rather than quietly written by something else.
                        try? await ReviewWriterResolver.ensureProvisioned()
                        await WeeklyReviewCoordinator.generateIfDue(
                            ctx: ctx, writer: ReviewWriterResolver.current(),
                            source: .foreground)
                        BackgroundReviewTask.arm()
                    }
                }
            }
            .task {
                // 0053 — provision before resolving. `current()` reads a cached
                // key, so without this the first foreground after a close always
                // resolves to no writer and settles the week as failed.
                try? await ReviewWriterResolver.ensureProvisioned()
                await WeeklyReviewCoordinator.generateIfDue(
                    ctx: ctx, writer: ReviewWriterResolver.current(),
                    source: .foreground)
                BackgroundReviewTask.arm()
            }
        }
        // The reflection asked to land on an app's mirror: push it once the reflection
        // cover has dismissed and the home stack is back in view.
        .onChange(of: mirrorRouter.pendingTargetId) { _, id in
            guard let id else { return }
            path.append(id)
            mirrorRouter.clear()
        }
    }

    private func pausedBanner(until: Date) -> some View {
        PausedBanner(until: until) { pause.resume() }
    }

    private var list: some View {
        List {
            // The paused card rides inside the list as a chromeless section (the
            // AskAppView tip-card pattern), so it shares the grouped background,
            // aligns with the cards, and scrolls with them.
            if let until = pause.until {
                Section {
                    pausedBanner(until: until)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            // 0045 — the latest wrapped review, when one exists. A dot marks an
            // unviewed week; the row never nags beyond that.
            if let latest = reviewStore.latest {
                Section {
                    Button {
                        wrappedRouter.present(latest)
                    } label: {
                        WeeklyReviewRow(review: latest)
                    }
                }
            }
            Section {
                ForEach(targets) { target in
                    NavigationLink(value: target.id) {
                        TargetRow(target: target)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func mirrorDestination(_ id: UUID) -> some View {
        if let t = target(for: id) {
            MirrorView(target: t)
        } else {
            ContentUnavailableView("App not found", systemImage: "questionmark.circle")
        }
    }

    private func target(for id: UUID) -> Target? {
        if let t = targets.first(where: { $0.id == id }) { return t }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id }); d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No apps yet", systemImage: "square.grid.2x2")
        } description: {
            Text("Add the apps you want to pause and reflect on before opening.")
        } actions: {
            Button("Add an app") { showingAdd = true }
                .buttonStyle(.borderedProminent)
        }
    }

}

private struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// The home row for the latest wrapped week (0045): archetype glyph, week
/// label, and an unviewed dot. Deliberately quiet — the loud part is inside.
private struct WeeklyReviewRow: View {
    let review: StoredReview

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.title3)
                .frame(width: 30)
                .foregroundStyle(.primary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your week, mirrored")
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .foregroundStyle(.primary)
                Text("Week ending \(review.weekEnding)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if review.viewedAt == nil {
                Circle().fill(.tint).frame(width: 9, height: 9)
                    .accessibilityLabel("New")
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

private struct TargetRow: View {
    let target: Target

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: target.sfSymbol)
                .font(.title3)
                .frame(width: 30)
                .foregroundStyle(.primary)
            Text(target.displayName)
                .font(.system(.body, design: .rounded).weight(.medium))
            Spacer()
        }
    }
}

import SwiftUI
import SwiftData

/// Quick-mode fallback (0013): when one multi-app automation fires without telling
/// us which app, the user taps it here — one tap, then straight into the reflection.
struct WhichAppView: View {
    // Only the apps the user is actively tracking (0016) show in the picker.
    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var targets: [Target]
    var onPick: (Target) -> Void
    /// "Other" — the opened app isn't in the list. For now this just lets the user
    /// through (we have no target/scheme to reflect on or deep-link back to yet).
    var onOther: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "hand.tap").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Which app are you opening?")
                .font(.system(.title2, design: .rounded).weight(.semibold))
            VStack(spacing: 10) {
                ForEach(targets) { t in
                    Button { onPick(t) } label: {
                        Label(t.displayName, systemImage: t.sfSymbol)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                }
                Button { onOther() } label: {
                    Label("Other", systemImage: "square.grid.2x2")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
            }
            .padding(.horizontal)
            Spacer()
        }
        .padding()
    }
}

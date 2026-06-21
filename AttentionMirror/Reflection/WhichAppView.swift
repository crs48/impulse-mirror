import SwiftUI
import SwiftData

/// Quick-mode fallback (0013): when one multi-app automation fires without telling
/// us which app, the user taps it here — one tap, then straight into the reflection.
struct WhichAppView: View {
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    var onPick: (Target) -> Void
    var onCancel: () -> Void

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
            }
            .padding(.horizontal)
            Spacer()
            Button("Never mind", action: onCancel)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

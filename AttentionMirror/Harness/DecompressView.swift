import SwiftUI

/// Where a tapped pull-out lands (0029). A calm surfacing moment: an optional breath
/// (the `SitWithTimer` ring reused from 0005), then three unhurried choices — go back
/// in, set another, or you're done. Never a scold; coming up for air is the win, and
/// diving back in is always allowed.
struct DecompressView: View {
    let pending: PendingHarness
    var onClose: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var breathed = false
    @State private var showingReArm = false

    private var target: Target? { TargetStore.shared.target(id: pending.targetId) }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Come up for air 🌊")
                    .font(.system(.title, design: .rounded).weight(.bold))
                Text("Your harness on \(pending.targetName) is up. No rush — you can always jump back in.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 8)

            if !breathed {
                VStack(spacing: 10) {
                    SitWithTimer(onDone: { breathed = true }, onBail: { breathed = true })
                    Text("A few seconds to land — or tap “Never mind” to skip.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                choices
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .sheet(isPresented: $showingReArm) {
            if let target {
                ArmHarnessSheet(
                    appName: target.displayName,
                    suggestedMinutes: HarnessSettings.shared.suggestedMinutes(for: target.id),
                    opensApp: false,
                    onArm: { m in
                        HarnessRouter.shared.resolveDone(sessionId: pending.sessionId)
                        HarnessScheduler.arm(target: target, minutes: m)
                        showingReArm = false
                        onClose()
                    },
                    onCancel: { showingReArm = false })
            }
        }
    }

    private var choices: some View {
        VStack(spacing: 12) {
            if target?.canDeepLink == true {
                Button { goBackIn() } label: {
                    Text("Go back in")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            }
            if target != nil {
                Button { showingReArm = true } label: {
                    Text("Set another")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
            }
            Button { done() } label: {
                Text("I'm done")
                    .font(.system(.headline, design: .rounded))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .tint(.secondary)
        }
    }

    private func goBackIn() {
        HarnessRouter.shared.resolveWentBackIn(sessionId: pending.sessionId)
        // Stamp the cooldown so the re-fired Shortcuts automation doesn't re-reflect
        // (0013 loop-breaker). The re-fire has no interception behind it, so 0038's
        // SilentOpen won't record it — harness "go back in" isn't counted as an open
        // (revisit if we decide it should be).
        RetriggerGuard.stamp(pending.targetId)
        if let target, let url = URL(string: target.urlScheme) {
            openURL(url) { _ in onClose() }
        } else {
            onClose()
        }
    }

    private func done() {
        HarnessRouter.shared.resolveDone(sessionId: pending.sessionId)
        onClose()
    }
}

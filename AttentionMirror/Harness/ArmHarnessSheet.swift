import SwiftUI
import UIKit

/// The one-tap duration picker for arming a pull-out harness (0029). Owns the
/// notification-permission UX in one place: it asks (or explains + links to Settings
/// if denied) before handing a chosen duration back to the caller via `onArm`.
struct ArmHarnessSheet: View {
    let appName: String
    var suggestedMinutes: Int
    /// The primary button reads "Open with a harness" from the stats screen, or
    /// "Set the harness" when re-arming from decompress.
    var opensApp: Bool = true
    var onArm: (Int) -> Void
    var onCancel: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var minutes: Int
    @State private var denied = false

    private let presets = HarnessSettings.shared.presetsMinutes

    init(appName: String, suggestedMinutes: Int, opensApp: Bool = true,
         onArm: @escaping (Int) -> Void, onCancel: @escaping () -> Void) {
        self.appName = appName
        self.suggestedMinutes = suggestedMinutes
        self.opensApp = opensApp
        self.onArm = onArm
        self.onCancel = onCancel
        _minutes = State(initialValue: suggestedMinutes)
    }

    var body: some View {
        VStack(spacing: 22) {
            if denied { deniedBody } else { pickerBody }
        }
        .padding(24)
        .presentationDetents([.height(denied ? 300 : 380)])
        .presentationDragIndicator(.visible)
    }

    private var pickerBody: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text("Pull me out of \(appName)")
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                Text("You'll get a gentle nudge to come up for air. You can always jump back in.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            // One-tap presets.
            HStack(spacing: 10) {
                ForEach(presets, id: \.self) { m in
                    Button { minutes = m } label: {
                        Text("\(m) min")
                            .font(.system(.callout, design: .rounded).weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(minutes == m ? Color.accentColor.opacity(0.18) : Color(.secondarySystemBackground)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(minutes == m ? Color.accentColor : .clear, lineWidth: 1.5))
                }
            }

            // Custom fine-tune.
            Stepper(value: $minutes, in: 1...120, step: 1) {
                Text("\(minutes) minute\(minutes == 1 ? "" : "s")")
                    .font(.system(.body, design: .rounded))
                    .monospacedDigit()
            }

            Button {
                Task { await confirm() }
            } label: {
                Text(opensApp ? "Open with a \(minutes)-min harness" : "Set a \(minutes)-min harness")
                    .font(.system(.headline, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var deniedBody: some View {
        VStack(spacing: 18) {
            Image(systemName: "bell.slash")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text("Notifications are off")
                .font(.system(.title3, design: .rounded).weight(.bold))
            Text("The harness pulls you out with a notification, so it needs permission. You can turn it on in Settings.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text("Open Settings").frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            Button("Not now") { onCancel() }
                .foregroundStyle(.secondary)
        }
    }

    /// Ask for permission if needed, then arm — or fall through to the explainer.
    private func confirm() async {
        let status = await HarnessScheduler.authorizationStatus()
        switch status {
        case .authorized, .provisional, .ephemeral:
            onArm(minutes)
        case .notDetermined:
            if await HarnessScheduler.requestAuthorization() { onArm(minutes) }
            else { denied = true }
        default:
            denied = true
        }
    }
}

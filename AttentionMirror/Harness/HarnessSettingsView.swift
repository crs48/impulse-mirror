import SwiftUI

/// Settings for the pull-out harness (0029). Off by default — this screen is where a
/// user deliberately opts into the second, self-chosen intervention. Mirrors the rest
/// of the Settings form.
struct HarnessSettingsView: View {
    @Bindable private var settings = HarnessSettings.shared

    var body: some View {
        Form {
            Section {
                Toggle("Offer a pull-out harness", isOn: $settings.enabled)
            } header: {
                Text("Pull-out harness")
            } footer: {
                Text("When you open an app, you can set a timer that later nudges you to come up for air. A rope you chose — it never blocks or locks anything, and you can always jump back in.")
            }

            if settings.enabled {
                Section {
                    Toggle("Break through Focus", isOn: $settings.timeSensitive)
                } footer: {
                    Text("Delivers the pull-out as a Time Sensitive notification, so it still reaches you when Focus or a scheduled summary is on.")
                }

                Section {
                    Toggle("Hold it during quiet hours", isOn: $settings.respectQuietHours)
                } footer: {
                    Text("Off by default — a pull-out you asked for still fires overnight. Turn on to hold it until morning (10pm–8am) instead.")
                }
            }
        }
        .navigationTitle("Pull-out harness")
        .navigationBarTitleDisplayMode(.inline)
    }
}

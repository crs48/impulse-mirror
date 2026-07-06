import SwiftUI

/// Settings for the momentary-state probe modules (0025): how much "spice" (cadence),
/// which packs are in play, and the optional Apple Health bridge. Mirrors the rest of
/// the Settings form.
struct ProbeSettingsView: View {
    @Bindable private var settings = ProbeSettings.shared

    private static let packNames: [String: String] = [
        "mood": "Mood", "energy": "Energy", "hydration": "Hydration",
        "hunger": "Hunger", "social": "Socializing",
    ]

    var body: some View {
        Form {
            Section {
                Picker("How often", selection: $settings.spice) {
                    Text("Never").tag(0)
                    Text("A little").tag(1)
                    Text("More").tag(2)
                    Text("Most").tag(3)
                }
            } header: {
                Text("Little check-ins")
            } footer: {
                Text("Now and then, a quick tap-only question about your state — mood, energy, and so on. They rotate, so it's a different one each time rather than the same survey twice. Skip any, anytime.")
            }

            Section("What to ask about") {
                ForEach(ProbeCatalog.packIds, id: \.self) { pack in
                    Toggle(Self.packNames[pack] ?? pack.capitalized, isOn: Binding(
                        get: { settings.optedPackIds.contains(pack) },
                        set: { on in
                            if on { settings.optedPackIds.insert(pack) }
                            else { settings.optedPackIds.remove(pack) }
                        }
                    ))
                }
            }

            Section {
                Toggle("Also save mood to Apple Health", isOn: $settings.writeToHealth)
            } footer: {
                Text("On iOS 18 and later, your mood-meter answers are written to Apple Health as State of Mind. Off by default — nothing leaves your device unless you turn this on.")
            }
        }
        .navigationTitle("Check-ins")
        .navigationBarTitleDisplayMode(.inline)
    }
}

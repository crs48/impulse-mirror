import SwiftUI
import SwiftData

/// Add a target app — pick a known one from the `SchemeRegistry`, or enter a
/// custom name + URL scheme + SF Symbol.
struct AddTargetView: View {
    let nextSortOrder: Int

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var scheme = ""
    @State private var symbol = "app.dashed"
    @State private var isSensitive = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Common apps") {
                    ForEach(SchemeRegistry.known) { entry in
                        Button {
                            name = entry.name
                            scheme = entry.scheme
                            symbol = entry.symbol
                        } label: {
                            HStack {
                                Label(entry.name, systemImage: entry.symbol)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if name == entry.name {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }

                Section {
                    TextField("Name", text: $name)
                    TextField("URL scheme (e.g. instagram://)", text: $scheme)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("SF Symbol", text: $symbol)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Details")
                } footer: {
                    Text("The URL scheme is how we send you back to the app after you choose to open it.")
                }

                Section {
                    Toggle("Private / sensitive", isOn: $isSensitive)
                } footer: {
                    Text("Sensitive apps are locked with Face ID and are never shared or included in your archetype (0002).")
                }

                if !symbol.isEmpty {
                    Section("Preview") {
                        Label(name.isEmpty ? "App name" : name, systemImage: symbol)
                    }
                }
            }
            .navigationTitle("Add app")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }.disabled(!isValid)
                }
            }
        }
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty &&
        !SchemeRegistry.normalize(scheme).isEmpty
    }

    private func save() {
        let target = Target(
            displayName: name.trimmingCharacters(in: .whitespaces),
            urlScheme: SchemeRegistry.normalize(scheme),
            sfSymbol: symbol.isEmpty ? "app.dashed" : symbol,
            isSensitive: isSensitive,
            sortOrder: nextSortOrder
        )
        ctx.insert(target)
        try? ctx.save()
        dismiss()
    }
}

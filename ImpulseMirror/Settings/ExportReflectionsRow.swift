import SwiftData
import SwiftUI

/// The export row — a user feature since 0086, promoted out of the Developer
/// section for the free launch: your data is yours, so the door out is always
/// visible, not a developer tool. It lives in Settings' Privacy section
/// because that section is about who can see your words, and this row is the
/// one that lets them leave the device — which is also why the flat app lock
/// still covers it (0054): the JSON holds every reflection in full, so the
/// button authenticates before it writes a byte.
///
/// "your data", not "your reflections", since 0093: the file is the whole
/// reach log now, wordless rows included, and the label should not promise
/// less than it hands over.
///
/// The share file is cleaned up when the sheet closes (0054 review): the
/// full-text JSON should not outlive its Face ID gated moment in tmp.
struct ExportReflectionsRow: View {
    @Environment(\.modelContext) private var ctx

    @State private var exportItem: ExportItem?

    var body: some View {
        Button {
            Task {
                if AppLock.shared.isActive,
                   !(await BiometricLock.authenticate(reason: "Export your data")) {
                    return
                }
                if let url = ReflectionsExport.write(ctx: ctx) {
                    exportItem = ExportItem(url: url)
                }
            }
        } label: {
            Label("Export your data", systemImage: "square.and.arrow.up")
        }
        // On the row, not a Section: modifiers directly on a `Section` can
        // fall outside what a `Form` recognises as its rows.
        .sheet(item: $exportItem, onDismiss: { ReflectionsExport.cleanup() }) { item in
            ShareLink(item: item.url) {
                Label("Share impulse-mirror-export.json", systemImage: "doc.text")
            }
            .padding()
            .compatDetents([.medium])
        }
    }

    private struct ExportItem: Identifiable {
        let id = UUID()
        let url: URL
    }
}

import SwiftData
import SwiftUI

/// The export row — a user feature since 0086, promoted out of the Developer
/// section for the free launch: your data is yours, so the door out is always
/// visible, not a developer tool. It lives in Settings' Privacy section
/// because that section is about who can see your words, and this row is the
/// one that lets them leave the device. What a tap does, lock included, is
/// `ExportDoor`'s, which the Overview shares (0094).
///
/// "your data", not "your reflections", since 0093: the file is the whole
/// reach log now, wordless rows included, and the label should not promise
/// less than it hands over.
struct ExportReflectionsRow: View {
    @Environment(\.modelContext) private var ctx
    @State private var door = ExportDoor()

    var body: some View {
        Button { door.open(ctx) } label: {
            HStack {
                Label("Export your data", systemImage: "square.and.arrow.up")
                if door.isWriting {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(door.isWriting)
        // On the row, not a Section: modifiers directly on a `Section` can
        // fall outside what a `Form` recognises as its rows.
        .exportDrawer(door)
    }
}

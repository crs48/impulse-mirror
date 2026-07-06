import Foundation
import SwiftData

/// Single shared SwiftData container so both the SwiftUI app and the
/// App Intent / EntityQuery (0001 interception) read the same store.
@MainActor
final class AppDatabase {
    static let shared = AppDatabase()

    let container: ModelContainer

    private init() {
        let schema = Schema([Target.self, Reason.self, Attempt.self,
                             JournalEntry.self, CheckInResponse.self, WebTarget.self,
                             WebVisit.self,
                             ChatMessage.self, StateSignal.self, HarnessSession.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }

    var context: ModelContext { container.mainContext }
}

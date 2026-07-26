import Foundation
import SwiftData

/// Single shared SwiftData container so both the SwiftUI app and the
/// App Intent / EntityQuery (0001 interception) read the same store.
@MainActor
final class AppDatabase {
    static let shared = AppDatabase()

    let container: ModelContainer

    private init() {
        let schema = Schema([Target.self, Reach.self, Open.self,
                             CheckInResponse.self, WebTarget.self, WebVisit.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            // The on-disk store is incompatible with the current schema and there is no
            // migration plan (0045). Rather than crash — the old `fatalError` here is the
            // landmine that silently dropped rows on the last breaking change — discard
            // the store and recreate it. Data on this prototype is not precious; a
            // breaking model change degrades to a clean reset, not a boot loop.
            Self.destroyStore(at: config.url)
            do {
                container = try ModelContainer(for: schema, configurations: [config])
            } catch {
                fatalError("Failed to create ModelContainer after store reset: \(error)")
            }
        }
    }

    /// Remove the SQLite store and its write-ahead sidecars so a fresh, empty store is
    /// created on the retry. Only reached when the store can't be opened at all.
    private static func destroyStore(at url: URL) {
        let fm = FileManager.default
        for suffix in ["", "-wal", "-shm"] {
            try? fm.removeItem(at: URL(fileURLWithPath: url.path + suffix))
        }
    }

    var context: ModelContext { container.mainContext }
}

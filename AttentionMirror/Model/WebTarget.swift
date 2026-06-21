import Foundation
import SwiftData

/// A website to reflect on inside the in-app mindful browser (0002). The most
/// private surface — nothing leaves the device, and sensitive sites inherit the
/// Face ID / no-share gate.
@Model
final class WebTarget {
    @Attribute(.unique) var id: UUID
    var host: String           // e.g. "reddit.com"
    var displayName: String
    var isSensitive: Bool
    var createdAt: Date

    init(host: String, displayName: String, isSensitive: Bool = false) {
        self.id = UUID()
        self.host = host.lowercased()
        self.displayName = displayName
        self.isSensitive = isSensitive
        self.createdAt = Date()
    }
}

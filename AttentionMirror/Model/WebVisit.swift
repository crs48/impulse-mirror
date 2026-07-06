import Foundation
import SwiftData

/// One stitched stay on a tracked site (0033). The Safari extension can't
/// observe a clean "tab closed" event on iOS, so the content script flushes
/// partial *slices* of visible time into the App Group outbox; on foreground
/// the app stitches slices for the same rule (gap < 60s, overlapping tabs
/// merged) into one of these rows. Honest, not forensic: the last slice may
/// be lost when Safari kills the page silently.
@Model
final class WebVisit {
    @Attribute(.unique) var id: UUID
    var webTarget: WebTarget?
    var startedAt: Date
    var seconds: Double         // union of visible time (multi-tab overlap not double-counted)
    var sliceCount: Int         // how many flushes made up the visit
    var endedReason: String     // kind of the final slice: "hidden" | "pagehide" | "heartbeat"

    init(webTarget: WebTarget?,
         startedAt: Date,
         seconds: Double,
         sliceCount: Int,
         endedReason: String) {
        self.id = UUID()
        self.webTarget = webTarget
        self.startedAt = startedAt
        self.seconds = seconds
        self.sliceCount = sliceCount
        self.endedReason = endedReason
    }
}

import Foundation
// 0052 — MetricKit is macOS 12+ and the Mac target's floor is 14. The Mac app is
// also the surface that gets *no* Xcode Organizer crash reports at all, because it
// ships Developer ID rather than Mac App Store — so this is its only first-party
// crash channel, and the old `os(iOS)` guard excluded precisely the platform that
// needed it most.
#if canImport(MetricKit)
import MetricKit
#endif

/// On-device crash/hang awareness via Apple's MetricKit (0015 Phase 3).
///
/// This is the answer to "a friend's app didn't load and we had no data."
/// MetricKit delivers diagnostic payloads (crashes, hangs, watchdog/OOM kills)
/// roughly once a day, entirely on device and with **no third-party SDK**. We
/// keep only a short, PII-free *summary* of the most recent one — counts plus
/// the app version, never stack traces or personal content — so the
/// troubleshooter can say "a recent crash was detected" and, **only if the user
/// opts in** (`TelemetryConsent`), attach that one line to a bug report. The raw
/// payloads never leave the device on their own.
@MainActor
final class CrashDiagnostics: NSObject {
    static let shared = CrashDiagnostics()

    private let summaryKey = "diagnostics.lastCrashSummary"
    private let dateKey = "diagnostics.lastCrashDate"

    /// A one-line, PII-free summary of the most recent crash/hang batch, if any.
    var latestSummary: String? { UserDefaults.standard.string(forKey: summaryKey) }
    var latestDate: Date? { UserDefaults.standard.object(forKey: dateKey) as? Date }

    /// Register for MetricKit diagnostics. Safe to call once at launch; no-op on
    /// platforms/builds without MetricKit (it never delivers in the Simulator).
    func start() {
        #if canImport(MetricKit)
        MXMetricManager.shared.add(self)
        #endif
    }

    /// The single line appended to a bug report — only when the user opted in.
    func reportLine() -> String? {
        guard let summary = latestSummary else { return nil }
        return "lastDiagnostic=\(summary)"
    }

    fileprivate func record(_ summary: String) {
        UserDefaults.standard.set(summary, forKey: summaryKey)
        UserDefaults.standard.set(Date(), forKey: dateKey)
    }
}

#if canImport(MetricKit)
extension CrashDiagnostics: MXMetricManagerSubscriber {
    // Aggregate performance metrics are not used — diagnostics only.
    nonisolated func didReceive(_ payloads: [MXMetricPayload]) {}

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        // Counts only — no stack traces, no personal content ever stored.
        var crashes = 0, hangs = 0, cpu = 0, disk = 0
        for p in payloads {
            crashes += p.crashDiagnostics?.count ?? 0
            hangs += p.hangDiagnostics?.count ?? 0
            cpu += p.cpuExceptionDiagnostics?.count ?? 0
            disk += p.diskWriteExceptionDiagnostics?.count ?? 0
        }
        guard crashes + hangs + cpu + disk > 0 else { return }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let summary = "crashes=\(crashes) hangs=\(hangs) cpu=\(cpu) disk=\(disk) v\(version)"
        Task { @MainActor in self.record(summary) }
    }
}
#endif

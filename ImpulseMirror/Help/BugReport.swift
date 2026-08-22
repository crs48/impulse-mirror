import Foundation

/// The "Report it" path (0051), restored — and re-pointed at support email
/// (August 2026): the repo is private and staying that way, so the old
/// prefilled-GitHub-issue URL 404'd for anyone who wasn't a collaborator.
///
/// (History: deleted in `6066e76`'s scope trim along with the troubleshooter,
/// which left `CrashDiagnostics.reportLine()` as dead code with zero callers
/// and made the published privacy policy describe a button no user could find.
/// This is that button.)
///
/// **Nothing is transmitted by the app.** We compose a `mailto:` URL; the user
/// reads the fully-rendered draft in their own mail client, on their own
/// account, and presses send themselves. That is what makes "the app sends
/// nothing on its own" literally true even with the operational stream in
/// place — and the prefilled body still must never contain anything they would
/// not want us to see: it is drawn from closed vocabularies and version
/// strings only.
enum BugReport {
    static let supportAddress = "support@impulsemirror.com"

    /// A prefilled support email. `nil` only if URL construction fails.
    ///
    /// The automatic section carries the app version, the OS, and — only with
    /// `.operational` consent — the MetricKit crash summary and recent failure
    /// codes. All of it is visible to the user before they send, and all of it
    /// is drawn from closed vocabularies or version strings. The apps they track,
    /// their reasons, and their journal never appear.
    @MainActor
    static func mailURL(consent: TelemetryConsent = .shared,
                        diagnostics: CrashDiagnostics = .shared,
                        ledger: FailureLog = .shared) -> URL? {
        var body = """
        What happened?


        What did you expect to happen?


        Steps to reproduce
        1.
        2.

        ----
        Filled in automatically. Edit or delete any of it before you send.

        - App version: \(version())
        - System: \(systemLine())
        """

        if consent.isEnabled(.operational) {
            if let crash = diagnostics.reportLine() {
                body += "\n- \(crash)"          // reportLine() finally has a caller
            }
            let failures = ledger.reportLines()
            if !failures.isEmpty {
                body += "\n- Recent failure codes:\n"
                    + failures.map { "  - \($0)" }.joined(separator: "\n")
            }
        } else {
            body += "\n- (Diagnostics are turned off, so no crash or failure"
                + " information is attached.)"
        }

        var components = URLComponents(string: "mailto:\(supportAddress)")
        components?.queryItems = [
            URLQueryItem(name: "subject", value: "Impulse Mirror problem report"),
            URLQueryItem(name: "body", value: body),
        ]
        return components?.url
    }

    static func version() -> String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    /// Platform and major OS version. Deliberately coarse: the exact point
    /// release plus the device model plus the locale is a fingerprint, and the
    /// major version is what actually explains a bug.
    static func systemLine() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        #if os(macOS)
        return "macOS \(v.majorVersion)"
        #else
        return "iOS \(v.majorVersion)"
        #endif
    }
}

/// The ledger as a shareable text file — the companion egress path (0051), for
/// when a user would rather send diagnostics through their own channel than
/// email support. Same content as the report's automatic section, nothing more.
enum LedgerExport {
    /// Remove the written file once its share sheet closes (0054 review).
    static func cleanup() {
        try? FileManager.default.removeItem(
            at: FileManager.default.temporaryDirectory
                .appendingPathComponent("impulse-mirror-diagnostics.txt"))
    }

    @MainActor
    static func write(ledger: FailureLog = .shared) -> URL? {
        var lines = ["Impulse Mirror diagnostics",
                     "App version: \(BugReport.version())",
                     "System: \(BugReport.systemLine())",
                     ""]
        if let crash = CrashDiagnostics.shared.reportLine() { lines.append(crash) }
        lines.append("Recent failure codes (newest first):")
        lines += ledger.records.isEmpty
            ? ["  (none)"]
            : ledger.reportLines(limit: FailureLog.cap).map { "  \($0)" }
        lines.append("")
        lines.append("Failure codes are a fixed list — they name what went wrong,")
        lines.append("never anything you logged.")

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("impulse-mirror-diagnostics.txt")
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}

import XCTest
import SwiftData
@testable import ImpulseMirror

/// The failure ledger's safety claim, enforced (0051).
///
/// The ledger is the one structure in the app that is *designed* to be looked at
/// after the fact and, with `.operational` consent, transmitted. Its whole claim is
/// "codes and bounded details, never content" — and a claim that isn't mechanically
/// enforced is a claim that will drift. Same bet `ReviewLint` and
/// `server/test/log.test.ts` already make.
final class FailureLogTests: XCTestCase {

    private func scratchDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ledger-\(UUID().uuidString)")
    }

    // MARK: - The app a failure concerns never leaves the device (0061)

    /// `FailureRecord.app` exists so the *user* can see which app's scheme
    /// broke, on their own device. It must never reach the two paths that
    /// leave it: the bug report, and the operational stream.
    ///
    /// This is a published promise, not a preference — privacy.md says a report
    /// "never contains the apps you track" — so it is worth a test that fails
    /// the moment someone helpfully adds the app to `reportLines`.
    @MainActor
    func testTheAppOnAFailureNeverReachesAReport() {
        let log = FailureLog(directory: scratchDir())
        for app in AppCode.allCases {
            log.record(.targetOpenFailed, app: app)
        }

        // The failure code itself is scrubbed before scanning: `target.open_failed`
        // legitimately contains "target", which is also Target-the-shop's app
        // code (0061 put it in the catalog). Without this the test fails on its
        // own vocabulary rather than on a leak.
        let report = log.reportLines(limit: FailureLog.cap)
            .map { $0.replacingOccurrences(of: FailureCode.targetOpenFailed.rawValue, with: "") }
            .joined(separator: "\n")
        for app in AppCode.allCases where app != .other {
            XCTAssertFalse(report.lowercased().contains(app.rawValue),
                           "the bug report named an app: \(app.rawValue)")
        }
        // It is still on the device, which is the whole point of the field.
        XCTAssertEqual(log.records.first?.app, AppCode.allCases.last)
    }

    /// The transmitted half of a record is `detail`, and `record(app:)` must not
    /// quietly populate it — that is the field CrashReporter forwards to Sentry.
    @MainActor
    func testRecordingAnAppLeavesTheTransmittedDetailEmpty() {
        let log = FailureLog(directory: scratchDir())
        log.record(.targetOpenFailed, app: .instagram)
        XCTAssertNil(log.records.first?.detail,
                     "app identity leaked into the transmitted detail field")
    }

    // MARK: - The no-content lint

    /// Drive **every** code through the ledger with hostile detail available, then
    /// assert that nothing from a real digest — app names, the user's words, spoken
    /// answers — appears anywhere in what the ledger holds or would report.
    @MainActor
    func testLedgerCarriesNoContentFromAHostileWeek() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let log = FailureLog(directory: scratchDir())

        for code in FailureCode.allCases {
            log.record(code, detail: "attempt=1 status=500 week=2026-W30")
        }

        // Everything the ledger holds, plus everything it would put in a report.
        let dump = (log.records.map { "\($0.code.rawValue) \($0.detail ?? "")" }
                    + log.reportLines(limit: FailureLog.cap))
            .joined(separator: "\n")

        for app in digest.apps.map(\.app) {
            XCTAssertFalse(dump.contains(app), "ledger leaked an app name: \(app)")
        }
        for answer in digest.loggedAnswers {
            guard answer.count > 8 else { continue }   // skip trivially short tokens
            XCTAssertFalse(dump.contains(answer), "ledger leaked an answer")
        }
        if let headline = digest.lastHeadline {
            XCTAssertFalse(dump.contains(headline))
        }
    }

    /// Every stored code round-trips as a member of the closed vocabulary — there
    /// is no way for a free-form string to have become a code.
    @MainActor
    func testEveryRecordedCodeIsInTheClosedVocabulary() {
        let log = FailureLog(directory: scratchDir())
        for code in FailureCode.allCases { log.record(code) }
        XCTAssertEqual(log.records.count, FailureCode.allCases.count)
        for record in log.records {
            XCTAssertNotNil(FailureCode(rawValue: record.code.rawValue))
        }
    }

    /// Codes are dotted, lowercase, and short — a shape nothing free-form fits.
    func testCodeVocabularyIsWellFormed() {
        for code in FailureCode.allCases {
            let raw = code.rawValue
            XCTAssertTrue(raw.contains("."), "\(raw) is not namespaced")
            XCTAssertTrue(raw.allSatisfy { $0.isLowercase || $0 == "." || $0 == "_" },
                          "\(raw) is not a plain lowercase token")
            XCTAssertLessThanOrEqual(raw.count, 40)
        }
    }

    // MARK: - Durability and bounds

    /// The reason the ledger is a file and not `OSLogStore`: it has to survive the
    /// relaunch between the failure and the user reporting it.
    @MainActor
    func testLedgerSurvivesARelaunch() {
        let dir = scratchDir()
        FailureLog(directory: dir).record(.reviewSaveThrew, detail: "2026-07-19")

        let reopened = FailureLog(directory: dir)
        XCTAssertEqual(reopened.records.count, 1)
        XCTAssertEqual(reopened.records.first?.code, .reviewSaveThrew)
        XCTAssertEqual(reopened.records.first?.detail, "2026-07-19")
    }

    @MainActor
    func testLedgerCapsGrowthAndKeepsTheNewest() {
        let dir = scratchDir()
        let log = FailureLog(directory: dir)
        for _ in 0..<(FailureLog.cap + 40) { log.record(.dataSaveThrew) }
        XCTAssertEqual(log.records.count, FailureLog.cap)

        // The distinguishing record goes in last, so it must be first out.
        log.record(.bridgeListenerFailed, detail: "port=48620")
        XCTAssertEqual(log.records.first?.code, .bridgeListenerFailed)
        XCTAssertEqual(log.records.count, FailureLog.cap)
        XCTAssertEqual(FailureLog(directory: dir).records.count, FailureLog.cap)
    }

    @MainActor
    func testDetailIsTruncatedHard() throws {
        let log = FailureLog(directory: scratchDir())
        log.record(.reviewWriterThrew, detail: String(repeating: "x", count: 10_000))
        let record = try XCTUnwrap(log.records.first)
        XCTAssertLessThanOrEqual(record.detail?.count ?? 0, 200,
                                 "an unbounded detail is how content sneaks in")
    }

    @MainActor
    func testClearEmptiesBothMemoryAndDisk() {
        let dir = scratchDir()
        let log = FailureLog(directory: dir)
        log.record(.webIngestThrew)
        log.clear()
        XCTAssertTrue(log.records.isEmpty)
        XCTAssertTrue(FailureLog(directory: dir).records.isEmpty)
    }

    // MARK: - The export path

    /// The ledger is included in the diagnostics export — and carries only codes.
    @MainActor
    func testLedgerExportContainsCodesAndNoContent() throws {
        FailureLog.shared.clear()
        FailureLog.shared.record(.reviewDigestEmpty, detail: "2026-07-19")
        let url = try XCTUnwrap(LedgerExport.write())
        let text = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(text.contains("review.digest_empty"))
        XCTAssertTrue(text.contains("Impulse Mirror diagnostics"))
        // The explanation matters as much as the content: a user reading this file
        // should be able to see for themselves that it holds nothing of theirs.
        XCTAssertTrue(text.contains("never anything you logged"))
        FailureLog.shared.clear()
    }

    /// The bug report never carries diagnostics without operational consent.
    @MainActor
    func testBugReportOmitsDiagnosticsWhenConsentIsOff() throws {
        let suite = "bugreport.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let consent = TelemetryConsent(defaults: defaults)
        consent.set(.operational, false)

        FailureLog.shared.clear()
        FailureLog.shared.record(.reviewWriterThrew, detail: "upstream_503")
        let url = try XCTUnwrap(BugReport.mailURL(consent: consent))
        let body = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "body" }?.value)

        XCTAssertFalse(body.contains("review.writer_threw"))
        XCTAssertTrue(body.contains("Diagnostics are turned off"))
        FailureLog.shared.clear()
    }

    @MainActor
    func testBugReportIncludesFailureCodesWithConsent() throws {
        let suite = "bugreport.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let consent = TelemetryConsent(defaults: defaults)   // operational defaults on

        FailureLog.shared.clear()
        FailureLog.shared.record(.reviewWriterThrew, detail: "upstream_503")
        let url = try XCTUnwrap(BugReport.mailURL(consent: consent))
        let body = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "body" }?.value)

        // The report is an email to support now (the repo is private, so the
        // old prefilled-issue URL 404'd for users).
        XCTAssertEqual(url.scheme, "mailto")
        XCTAssertTrue(body.contains("review.writer_threw"))
        // Coarse system line only — no point release, no device model.
        XCTAssertFalse(body.contains(ProcessInfo.processInfo.operatingSystemVersionString))
        FailureLog.shared.clear()
    }
}

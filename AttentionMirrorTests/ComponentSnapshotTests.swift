import XCTest
import SwiftUI
@testable import AttentionMirror

#if canImport(UIKit)
import UIKit

/// Pixel goldens for the design-system components (0060) — the visual
/// regression guard the token/component refactor otherwise lacks. Light
/// appearance only until the night palette exists (phase 5 doubles the
/// matrix).
///
/// Goldens live in `AttentionMirrorTests/ComponentSnapshots/`, located via
/// `#filePath` like the review goldens. A missing golden is recorded and the
/// test fails once, asking for a re-run; re-record after a deliberate visual
/// change with:
///
/// ```sh
/// TEST_RUNNER_RECORD_SNAPSHOTS=1 xcodebuild -project AttentionMirror.xcodeproj \
///   -scheme AttentionMirror -destination "id=<sim>" \
///   -only-testing:AttentionMirrorTests/ComponentSnapshotTests test
/// ```
///
/// The comparison tolerates tiny anti-aliasing drift (per-channel delta ≤ 4,
/// up to 0.5% of pixels) so an OS point release doesn't flake the suite; a
/// real layout or colour change still fails loudly.
@MainActor
final class ComponentSnapshotTests: XCTestCase {

    // MARK: - The components

    func testPrimaryAction() throws {
        try snapshot("primary-action", width: 390) {
            PrimaryAction("Open Reddit") {}
        }
    }

    func testSecondaryAction() throws {
        try snapshot("secondary-action", width: 390) {
            SecondaryAction("See your Reddit mirror") {}
        }
    }

    func testActionStack() throws {
        try snapshot("action-stack", width: 390) {
            ActionStack {
                SecondaryAction("See your Reddit mirror") {}
                PrimaryAction("Open Reddit") {}
            }
        }
    }

    func testCardWithAppRows() throws {
        try snapshot("card-app-rows", width: 390) {
            Card {
                AppRow(name: "Reddit", detail: "14 today")
                CardDivider(inset: Tokens.rowDividerInset)
                AppRow(name: "Instagram", detail: "4 today")
                CardDivider(inset: Tokens.rowDividerInset)
                AppRow(name: "Slack", detail: "5 today")
            }
            .padding(Tokens.gutter)
        }
    }

    func testStatHeadline() throws {
        try snapshot("stat-headline", width: 390) {
            StatHeadline("You reached for your apps 23 times today")
                .padding(Tokens.gutter)
        }
    }

    func testSectionLabelTones() throws {
        try snapshot("section-labels", width: 390) {
            VStack(spacing: Tokens.Space.s) {
                SectionLabel("Your mirrors")
                SectionLabel("When you reach", tone: .strong)
            }
            .padding(Tokens.gutter)
        }
    }

    func testDotPlot() throws {
        // A fixed histogram: quiet morning, midday cluster, evening tail,
        // plus out-of-window reaches (7am, 11pm) that fold into the edges.
        var hourly = Array(repeating: 0, count: 24)
        hourly[7] = 1; hourly[9] = 1; hourly[11] = 3; hourly[12] = 4
        hourly[13] = 2; hourly[14] = 6; hourly[16] = 2; hourly[18] = 1
        hourly[19] = 1; hourly[23] = 2
        return try snapshot("dot-plot", width: 390) {
            DotPlot(hourly: hourly)
                .padding(Tokens.gutter)
        }
    }

    // MARK: - The home screen's states (0060)

    private static let homeRows: [HomeScroll.Row] = [
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
              name: "Reddit", count: "14 today"),
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
              name: "Instagram", count: "4 today"),
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
              name: "Slack", count: "5 today"),
    ]

    /// A pinned Tuesday for the date line, so goldens survive the calendar.
    private static var pinnedDate: Date {
        var parts = DateComponents()
        parts.year = 2026; parts.month = 7; parts.day = 21; parts.hour = 12
        return Calendar.current.date(from: parts)!
    }

    private static var homeHistogram: [Int] {
        var hourly = Array(repeating: 0, count: 24)
        hourly[9] = 1; hourly[11] = 3; hourly[12] = 4; hourly[13] = 2
        hourly[14] = 6; hourly[16] = 2; hourly[18] = 1; hourly[19] = 1
        return hourly
    }

    func testHomeNormal() throws {
        try snapshot("home-normal", width: 390, height: 700) {
            HomeScroll(date: Self.pinnedDate,
                       greeting: "Good evening.",
                       headline: "You reached for your apps 23 times today",
                       hourly: Self.homeHistogram,
                       rows: Self.homeRows).content
        }
    }

    func testHomeQuietDay() throws {
        try snapshot("home-quiet", width: 390, height: 700) {
            HomeScroll(date: Self.pinnedDate,
                       greeting: "Good morning.",
                       headline: "You haven't reached for your apps today",
                       hourly: nil,
                       rows: Self.homeRows).content
        }
    }

    func testHomePaused() throws {
        // `.distantFuture` hits PausePhrase's "until you unpause" branch, the
        // only wording that is independent of the wall clock.
        try snapshot("home-paused", width: 390, height: 700) {
            HomeScroll(pausedUntil: .distantFuture,
                       date: Self.pinnedDate,
                       greeting: "Good evening.",
                       headline: "You reached for your apps 23 times today",
                       hourly: Self.homeHistogram,
                       rows: Self.homeRows).content
        }
    }

    // MARK: - Dynamic Type (0060 phase 0 moved the intercept onto text styles)

    /// The intercept's headline and actions at the largest non-accessibility
    /// size and at the first accessibility size. These goldens are the
    /// regression guard for the reflow the type migration introduced.
    func testActionStackAtXXL() throws {
        try snapshot("action-stack-xxl", width: 390, type: .xxLarge) {
            ActionStack {
                SecondaryAction("See your Reddit mirror") {}
                PrimaryAction("Open Reddit") {}
            }
        }
    }

    func testStatHeadlineAtAccessibilityMedium() throws {
        try snapshot("stat-headline-a11y", width: 390, type: .accessibility1) {
            StatHeadline("You've reached for Reddit 14 times today.")
                .padding(Tokens.gutter)
        }
    }

    // MARK: - Harness

    private func snapshot<V: View>(_ name: String, width: CGFloat,
                                   height: CGFloat? = nil,
                                   type: DynamicTypeSize = .large,
                                   @ViewBuilder _ content: () -> V) throws {
        // Deterministic ground and appearance: every component sits on the
        // token surface, pinned to light and (by default) .large type like a
        // device at default settings. `height` pins scrolling content to a
        // viewport.
        let view = ZStack(alignment: .top) { Tokens.surface; content() }
            .frame(width: width)
            .frame(height: height)
            .environment(\.colorScheme, .light)
            .dynamicTypeSize(type)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.uiImage, let png = image.pngData() else {
            XCTFail("\(name): render produced no image"); return
        }

        let url = Self.goldensDir.appendingPathComponent("\(name).png")
        let record = ProcessInfo.processInfo.environment["RECORD_SNAPSHOTS"] == "1"
        guard !record, FileManager.default.fileExists(atPath: url.path) else {
            try FileManager.default.createDirectory(at: Self.goldensDir,
                                                    withIntermediateDirectories: true)
            try png.write(to: url)
            if record { return }
            XCTFail("\(name): no golden existed; recorded one. Re-run to compare.")
            return
        }

        let golden = try Data(contentsOf: url)
        if let mismatch = Self.compare(png, golden) {
            // Write the failing render next to the golden for eyeballing.
            let failed = Self.goldensDir.appendingPathComponent("\(name).failed.png")
            try? png.write(to: failed)
            XCTFail("\(name): \(mismatch). Failing render at \(failed.path); "
                    + "re-record with TEST_RUNNER_RECORD_SNAPSHOTS=1 if intended.")
        }
    }

    private static let goldensDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("ComponentSnapshots")

    /// nil when the images match; otherwise a human-readable reason.
    /// Byte-equal short-circuits; otherwise decode and compare pixels with a
    /// small anti-aliasing tolerance.
    private static func compare(_ current: Data, _ golden: Data) -> String? {
        if current == golden { return nil }
        guard let a = rgba(current), let b = rgba(golden) else {
            return "could not decode one of the images"
        }
        guard a.width == b.width, a.height == b.height else {
            return "size changed: \(b.width)x\(b.height) -> \(a.width)x\(a.height)"
        }
        var differing = 0
        for i in stride(from: 0, to: a.pixels.count, by: 4) {
            for c in 0..<4 where abs(Int(a.pixels[i + c]) - Int(b.pixels[i + c])) > 4 {
                differing += 1; break
            }
        }
        let total = a.pixels.count / 4
        let limit = Int(Double(total) * 0.005)
        guard differing > limit else { return nil }
        return "\(differing) of \(total) pixels differ (allowed \(limit))"
    }

    private static func rgba(_ data: Data) -> (width: Int, height: Int, pixels: [UInt8])? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (w, h, pixels)
    }
}
#endif

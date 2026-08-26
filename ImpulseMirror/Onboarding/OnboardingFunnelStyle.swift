import SwiftUI

/// Every user-facing string the funnel ships, in one registry so the copy
/// lint test can walk the lot (the `SurveyCopy` pattern — banned tokens, no
/// em dashes, no " | ", no slot leaks). Deviations from the design board are
/// deliberate and lint- or law-driven: em-dashed lines become sentences
/// (the Wave 1 retro precedent), and bar-less titles take the app's Title
/// Case rule (`OnboardingScreenHeader`).
///
/// Prices are conspicuously absent: every price string renders from live
/// `Product.price` values (0082 finding 4), and the funnel test suite greps
/// these sources to prove no dollar literal ever creeps in.
enum FunnelCopy {

    // Step counter (the design's gold eyebrow).
    static func step(_ n: Int, _ suffix: String? = nil) -> String {
        let base = "STEP \(n) OF 5"
        guard let suffix else { return base }
        return "\(base) \u{00B7} \(suffix)"
    }

    // Step 1 · the picker (1a).
    static let pickTitle = "Pick One App to Mirror"
    static let pickSubtitle = "One app, one week. You can mirror more later."
    static func seeAll(_ count: Int) -> String { "See all \(count) supported apps" }
    static func mirrorCTA(_ app: String) -> String { "Mirror \(app)" }

    // Step 1 · the catalog sheet (1b).
    static let catalogTitle = "Every App We Support"
    static let searchPlaceholder = "Search apps"
    static let requestLead = "Don't see yours? If it opens from your home screen, we can probably mirror it."
    static let requestCTA = "Request an app"
    static let requestSubject = "Impulse Mirror app request"
    static func requestBody(appName: String) -> String {
        """
        Which app is missing?
        \(appName)

        Anything about how you use it that a one week study needs to know?

        """
    }

    // Step 2 · the demo (1c–1e).
    static let demoBadge = "DEMO"
    static func demoSticker(_ app: String) -> String { "imagine you just tapped \(app)" }
    static let skipDemo = "Skip demo"
    static func demoSaveCTA(_ app: String) -> String { "Save & Open \(app)" }
    static let savedTitle = "Saved.\nThat's the whole ritual."
    static func savedCardCaption(_ app: String, time: String) -> String { "Today \(time) \u{00B7} \(app)" }
    static let savedNote = "In real life this takes about five seconds. Speak it or type it, then the app opens like normal."
    static let savedNext = "Next"
    static func countHeadline(_ app: String, times: Int) -> String {
        "You'd have reached for \(app) \(times) times today."
    }
    static let countNote = "Each mirror moment adds up to your weekly report. No blocking, no limits. Just a count you actually see."
    static func ghostOpen(_ app: String) -> String { "Open \(app)" }
    static let ghostAside = "(this is where it would)"
    static let continueSetup = "Continue Setup Instead"

    // Step 4 · the purchase (1h).
    static let purchaseTitleFirst = "Start Your Week 1 Study"
    static let purchaseTitleRepeat = "Start Your Next Study"
    static func purchaseSubtitle(_ app: String) -> String {
        "Seven days of mirroring \(app), ending in a report that's yours to keep."
    }
    static let benefits = [
        "Every reach counted, every reason kept",
        "Your reasons clustered into threads by AI",
        "Closing questions only your week could raise",
        "A shareable report: patterns, words, reflection",
    ]
    static let priceCardTitleFirst = "Week 1 study"
    static let priceCardTitleRepeat = "Your next study"
    static let priceCardCaption = "One week \u{00B7} one app \u{00B7} one report"
    static let priceCaption = "one time"
    static func repeatLine(price: String) -> String {
        "Liked it? Future studies are \(price). Nothing auto-renews."
    }
    static let repeatLineBare = "Nothing auto-renews."
    static func startCTA(week1: Bool, price: String) -> String {
        week1 ? "Start Week 1 \u{00B7} \(price)" : "Start Study \u{00B7} \(price)"
    }
    static let decline = "Not yet. Keep exploring"
    static let sampleBadge = "SAMPLE"
    static let sampleEyebrow = "STUDY REPORT"
    static let sampleReflection = "YOUR REFLECTION"
    static let storeUnavailable = "The App Store didn't answer, so prices can't show yet."
    static let storeRetry = "Try Again"
    static let purchaseFailed = "The purchase didn't go through. Nothing was charged twice; you can retry."

    /// The lint walk. Composed strings appear with representative fills.
    static var all: [String] {
        [step(1), step(3, "BASELINE"),
         pickTitle, pickSubtitle, seeAll(42), mirrorCTA("Instagram"),
         catalogTitle, searchPlaceholder, requestLead, requestCTA,
         requestSubject, requestBody(appName: "Instagram"),
         demoBadge, demoSticker("Instagram"), skipDemo, demoSaveCTA("Instagram"),
         savedTitle, savedCardCaption("Instagram", time: "2:47 PM"), savedNote,
         savedNext, countHeadline("Instagram", times: 4), countNote,
         ghostOpen("Instagram"), ghostAside, continueSetup,
         purchaseTitleFirst, purchaseTitleRepeat, purchaseSubtitle("Instagram"),
         priceCardTitleFirst, priceCardTitleRepeat, priceCardCaption,
         priceCaption, repeatLine(price: "(price)"), repeatLineBare,
         startCTA(week1: true, price: "(price)"),
         startCTA(week1: false, price: "(price)"),
         decline, sampleBadge, sampleEyebrow, sampleReflection,
         storeUnavailable, storeRetry, purchaseFailed]
         + benefits
    }
}

/// The funnel's gold accents, borrowed from the report's palette (the same
/// design system: 1a's eyebrow, 1c's sticker, and 1h's price dot are the
/// report's accent family). One local addition: the sticker's dark-amber
/// text, which the report never needed a token for.
enum FunnelStyle {
    static let accent = ReportPalette.accent
    static let stickerGround = ReportPalette.intentionGround
    static let stickerBorder = ReportPalette.intentionBorder
    static let stickerText = Color(light: 0x8A6D1C, dark: 0xD9B13B)
}

/// The gold step counter every funnel screen opens with (the boards'
/// "STEP N OF 5" register).
struct FunnelEyebrow: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.amCaption.weight(.bold))
            .kerning(1.4)
            .foregroundStyle(FunnelStyle.accent)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The DEMO sticker (1c–1e): a rotated gold pill that cannot be mistaken for
/// product UI. The rotation is the design's own -2 degrees — the sticker is
/// *applied over* the screen, not laid out in it, and sitting square would
/// read as a caption.
struct DemoSticker: View {
    /// The 1c note ("imagine you just tapped Instagram"); nil on the saved
    /// and count screens, where the badge stands alone.
    var note: String?

    var body: some View {
        HStack(spacing: 7) {
            Text(FunnelCopy.demoBadge)
                .font(.amCaption.weight(.heavy))
                .kerning(1.2)
            if let note {
                Text(note)
                    .font(.amCaption.weight(.semibold))
            }
        }
        .foregroundStyle(FunnelStyle.stickerText)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(FunnelStyle.stickerGround)
                .overlay(Capsule().strokeBorder(FunnelStyle.stickerBorder,
                                                lineWidth: 2))
        )
        .rotationEffect(.degrees(-2))
        .accessibilityElement(children: .combine)
    }
}

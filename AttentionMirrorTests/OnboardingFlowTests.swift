import XCTest
import SwiftData
@testable import AttentionMirror

/// The flow's non-visual contracts (0072): the step that has to survive the
/// trip to Shortcuts, and the one place a Mirror gets created.
@MainActor
final class OnboardingFlowTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV3.self),
                                           configurations: config)
        return ModelContext(container)
    }

    private func entry(_ name: String) throws -> SchemeRegistry.Entry {
        try XCTUnwrap(SchemeRegistry.known.first { $0.name == name })
    }

    // MARK: - The shortlist is real

    /// The picker reads its five out of the catalog rather than hardcoding
    /// them, so a rename or a scheme fix reaches this screen too. If one of
    /// these ever leaves `SchemeRegistry`, the row silently disappears from
    /// the most important screen in the product.
    func testTheShortlistAppsAllExistInTheCatalog() {
        for name in ["Reddit", "Instagram", "TikTok", "YouTube", "X"] {
            XCTAssertNotNil(SchemeRegistry.known.first { $0.name == name },
                            "\(name) is on the onboarding shortlist but not in the catalog")
        }
    }

    // MARK: - Creating the first Mirror

    func testTrackingCreatesOneTarget() throws {
        let ctx = try makeContext()
        let target = MirrorCreation.track(try entry("Reddit"), in: ctx)

        XCTAssertEqual(target.displayName, "Reddit")
        XCTAssertTrue(target.isTracked)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 1)
    }

    /// Tracking the same app twice must not mint a second row — and above all
    /// must not mint a second **UUID**. Shortcuts automations pin `Target.id`
    /// forever (0065), so a duplicate would leave the user's automation
    /// pointing at a Mirror nothing else refers to.
    func testTrackingTwiceReusesTheRowAndItsUUID() throws {
        let ctx = try makeContext()
        let first = MirrorCreation.track(try entry("Reddit"), in: ctx)
        let id = first.id

        let second = MirrorCreation.track(try entry("Reddit"), in: ctx)

        XCTAssertEqual(second.id, id, "a target's UUID is a permanent public identifier")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 1)
    }

    /// Untracking is soft (0016): the row and its history stay. Re-tracking
    /// has to revive that row rather than start a new one beside it.
    func testRetrackingRevivesTheUntrackedRow() throws {
        let ctx = try makeContext()
        let first = MirrorCreation.track(try entry("Instagram"), in: ctx)
        first.isTracked = false
        try ctx.save()

        let again = MirrorCreation.track(try entry("Instagram"), in: ctx)

        XCTAssertEqual(again.id, first.id)
        XCTAssertTrue(again.isTracked)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 1)
    }

    // MARK: - The carousel's proportions hold on every phone

    /// Every device the app runs on, as (name, points, top inset, bottom inset).
    /// The mockups were drawn at 402×874; the first build hardcoded that and
    /// read badly on a 13 mini, which is what these assertions exist to catch
    /// without a device in hand.
    private static let devices: [(name: String, w: CGFloat, h: CGFloat,
                                  top: CGFloat, bottom: CGFloat)] = [
        ("SE 3rd gen", 375, 667, 20, 0),
        ("13 mini",    375, 812, 50, 34),
        ("16 Pro",     402, 874, 59, 34),
        ("16 Pro Max", 440, 956, 62, 34),
    ]

    /// Page height after the carousel's own chrome: the dots and their padding,
    /// and the action stack's capsule.
    private func pageHeight(_ d: (name: String, w: CGFloat, h: CGFloat,
                                  top: CGFloat, bottom: CGFloat)) -> CGFloat {
        d.h - d.top - d.bottom - 23 - 60
    }

    /// The tallest illustration must fit its band everywhere. If it does not,
    /// the art overflows into the headline — silently, and only on hardware.
    func testEveryIllustrationFitsItsBandOnEveryDevice() {
        for d in Self.devices {
            let band = pageHeight(d) * OnboardingLayout.artBand
            let scale = OnboardingLayout.artScale(
                availableWidth: d.w - Tokens.gutter * 2, bandHeight: band)
            for page in OnboardingPage.allCases {
                let drawn = page.artDesignSize.height * scale
                XCTAssertLessThanOrEqual(drawn, band + 0.5,
                                         "\(page) overflows its band on \(d.name)")
            }
        }
    }

    /// The bands plus a two-line headline must leave room, or the page runs
    /// past the dots.
    func testThePageFitsItsBandsOnEveryDevice() {
        let twoLineHeadline: CGFloat = 56     // .amHeadline at 22pt, two lines
        for d in Self.devices {
            let page = pageHeight(d)
            let used = page * (OnboardingLayout.artTopBand
                               + OnboardingLayout.artBand
                               + OnboardingLayout.artToHeadline) + twoLineHeadline
            XCTAssertLessThan(used, page, "the page overflows on \(d.name)")
        }
    }

    /// On the device the mockups were drawn at, the scale is 1: the artwork
    /// renders at the size it was measured. That is what makes the design
    /// sizes in `artDesignSize` meaningful rather than arbitrary.
    func testArtRendersAtDesignSizeOnTheMockupDevice() {
        let mock = Self.devices.first { $0.name == "16 Pro" }!
        let band = pageHeight(mock) * OnboardingLayout.artBand
        let scale = OnboardingLayout.artScale(
            availableWidth: mock.w - Tokens.gutter * 2, bandHeight: band)
        XCTAssertEqual(scale, 1.0, accuracy: 0.02,
                       "the mockup device should render the art as drawn")
    }

    /// Never upscaled. Without the cap, a drawing getting *shorter* enlarges
    /// every other page — page four lost 24pt when its habit pills were laid
    /// out, and the carousel would have grown 8% in response.
    func testArtIsNeverDrawnLargerThanItsDesignSize() {
        for d in Self.devices {
            let band = pageHeight(d) * OnboardingLayout.artBand
            let scale = OnboardingLayout.artScale(
                availableWidth: d.w - Tokens.gutter * 2, bandHeight: band)
            XCTAssertLessThanOrEqual(scale, 1.0, "\(d.name) upscales the art")
        }
    }

    /// Smaller phone, smaller art — never the reverse. The bug this replaces
    /// scaled each drawing to fill the band independently, which inverted the
    /// sizes: page one's grid grew to match page four's mirror.
    func testArtNeverGrowsOnASmallerScreen() {
        var previous: CGFloat = 0
        for d in Self.devices {   // ordered smallest to largest
            let band = pageHeight(d) * OnboardingLayout.artBand
            let scale = OnboardingLayout.artScale(
                availableWidth: d.w - Tokens.gutter * 2, bandHeight: band)
            XCTAssertGreaterThanOrEqual(scale, previous,
                                        "\(d.name) scales art down from a smaller phone")
            previous = scale
        }
    }

    // MARK: - The ambient motion

    /// **The one that matters.** The slide-four effect is a pill breaking up
    /// *on contact* with the circle, and that only reads if three separate
    /// curves agree about a single instant: the wrapper finishes drifting in,
    /// the pill puffs, and the particles fire. A few hundredths out and the
    /// pill bursts short of the circle, or after passing through it.
    func testThePillBurstsExactlyWhenItArrives() {
        let contact = OnboardingMotion.contact
        XCTAssertEqual(OnboardingMotion.drift(contact), 0, accuracy: 0.001,
                       "the wrapper must have arrived by the moment of contact")
        XCTAssertGreaterThan(OnboardingMotion.zap(contact).scale, 1.0,
                             "the pill should be puffing at contact")
        XCTAssertEqual(OnboardingMotion.poof(contact).opacity, 0, accuracy: 0.001,
                       "particles fire just after contact, not before")
        XCTAssertGreaterThan(OnboardingMotion.poof(contact + 0.02).opacity, 0.5,
                             "and are visible immediately after")
    }

    /// Before the drift completes the pill must still be out in front of the
    /// circle, or it arrives early and hangs there.
    func testThePillIsStillTravellingBeforeContact() {
        XCTAssertEqual(OnboardingMotion.drift(0.5), 1, accuracy: 0.001)
        XCTAssertGreaterThan(OnboardingMotion.drift(0.6), 0.3)
        XCTAssertLessThan(OnboardingMotion.drift(0.75), 0.15)
    }

    /// The calm hold: a readable stretch where the pill simply sits there.
    /// Without it the whole thing is a flicker.
    func testThePillHoldsStillLongEnoughToRead() {
        for p in stride(from: 0.55, through: 0.75, by: 0.05) {
            XCTAssertEqual(OnboardingMotion.zap(p).opacity, 1, accuracy: 0.001,
                           "the pill should be fully visible at \(p)")
            XCTAssertEqual(OnboardingMotion.zap(p).scale, 1, accuracy: 0.001)
        }
    }

    /// One burst every 2.2s and never two at once — the delays are a third of
    /// the cycle apart, so the three pills are evenly spaced around it.
    func testTheThreeHabitsNeverBurstTogether() {
        let cycle = OnboardingMotion.burstCycle
        let phases = OnboardingMotion.burstDelays.map { $0 / cycle }
        XCTAssertEqual(OnboardingMotion.burstDelays.count, 3)
        for (a, b) in zip(phases, phases.dropFirst()) {
            XCTAssertEqual(b - a, 1.0 / 3.0, accuracy: 0.01)
        }
    }

    /// Still is not "the animation at zero" — `zap` at zero is *hidden*, so a
    /// Reduce Motion or off-screen page rendered from a zero clock would show
    /// three invisible pills and no habits at all.
    func testTheStillFrameShowsEveryHabit() {
        for delay in OnboardingMotion.burstDelays {
            let rest = OnboardingMotion.habitFrame(nil, delay: delay)
            XCTAssertEqual(rest.pillOpacity, 1, accuracy: 0.001)
            XCTAssertEqual(rest.pillScale, 1, accuracy: 0.001)
            XCTAssertEqual(rest.drift, 0, accuracy: 0.001,
                           "a still pill sits where it lands, not out in space")
            XCTAssertEqual(rest.particleOpacity, 0, accuracy: 0.001,
                           "and nothing is mid-burst")
        }
    }

    /// Why the still frame is assembled rather than picked: there is **no**
    /// phase in the cycle where a pill is both arrived and calm. It bursts the
    /// moment it lands — which is the effect — so anyone who "simplifies" the
    /// resting frame into a single phase will reintroduce either a pill
    /// hanging in space or three invisible ones.
    func testNoSinglePhaseIsBothArrivedAndCalm() {
        for step in 0...1000 {
            let p = Double(step) / 1000
            let arrived = OnboardingMotion.drift(p) < 0.001
            let calm = OnboardingMotion.zap(p).opacity > 0.999
                && abs(OnboardingMotion.zap(p).scale - 1) < 0.001
            XCTAssertFalse(arrived && calm,
                           "phase \(p) is both arrived and calm; the still frame "
                           + "could be a phase after all, and this test is wrong")
        }
    }

    /// The other loops' still frames, each of which has to be the sensible
    /// one rather than an arbitrary point on the curve.
    func testTheAmbientLoopsRestSensibly() {
        XCTAssertEqual(OnboardingMotion.float(nil, duration: 3.6), 0,
                       "a still bubble sits level")
        XCTAssertEqual(OnboardingMotion.ripple(nil, duration: 3).opacity, 0,
                       "a frozen ripple is just a stray ring")
        // Its brightest, whatever that is — not a hardcoded 1, so calming the
        // shimmer does not silently leave the still frame brighter than any
        // frame the animation actually reaches.
        let curve: [Double] = stride(from: 0.0, through: 4.2, by: 0.05)
            .map { OnboardingMotion.twinkle($0, duration: 4.2).opacity }
        let brightest: Double = curve.max() ?? 0
        XCTAssertEqual(OnboardingMotion.twinkle(nil, duration: 4.2).opacity, brightest,
                       accuracy: 0.01, "a still spark is lit, not dimmed mid-breath")
    }

    /// The ripple has to go fully quiet, or each one starts by crossfading
    /// into the tail of the last and the whole thing smears — which is what
    /// the two overlapping filled halos did.
    func testTheRippleFallsCompletelySilent() {
        let d = 2.6
        let quiet = (0...200).map { Double($0) / 200 * d }
            .filter { OnboardingMotion.ripple($0, duration: d).opacity == 0 }
        XCTAssertGreaterThan(Double(quiet.count) / 201, 0.3,
                             "the ripple should be absent for a real stretch of the cycle")
    }

    /// It starts at the disc's own edge, at full strength, so there is a crisp
    /// line to see before it expands.
    func testTheRippleStartsCrispOnTheEdge() {
        let start = OnboardingMotion.ripple(0, duration: 2.6)
        XCTAssertEqual(start.scale, 1, accuracy: 0.001, "it begins on the disc edge")
        XCTAssertGreaterThan(start.opacity, 0.2, "and is visible the instant it appears")
        XCTAssertLessThan(start.opacity, 0.4, "but never solid")
        // Fainter and thinner as it goes out.
        let later = OnboardingMotion.ripple(1.0, duration: 2.6)
        XCTAssertLessThan(later.opacity, start.opacity)
        XCTAssertLessThan(later.lineWidth, start.lineWidth)
        XCTAssertGreaterThan(later.scale, start.scale)
    }

    /// The three quotes bob at near-but-unequal periods with staggered starts,
    /// which is what stops them drifting back into step and reading as one
    /// object with three parts.
    func testTheQuotesNeverBobInUnison() {
        let periods = ReflectArt.quotes.map(\.bob)
        XCTAssertEqual(Set(periods).count, periods.count, "durations must differ")
        let lags = ReflectArt.quotes.map(\.lag)
        XCTAssertEqual(Set(lags).count, lags.count, "starts must be staggered")
    }

    /// A loop has to return to where it began, or it jumps every cycle.
    func testTheLoopsAreContinuousAcrossTheirSeam() {
        let d = 3.0
        XCTAssertEqual(OnboardingMotion.twinkle(0, duration: d).opacity,
                       OnboardingMotion.twinkle(d - 0.001, duration: d).opacity,
                       accuracy: 0.01)
        XCTAssertEqual(OnboardingMotion.float(0, duration: d),
                       OnboardingMotion.float(d * 2 - 0.001, duration: d),
                       accuracy: 0.05)
    }

    // MARK: - A habit bursts the instant it touches the circle

    /// The requirement, stated geometrically: at the moment of contact the
    /// pill's **nearest edge** is exactly on the circle. Not its centre — that
    /// was the bug, and it let the leading half cross well inside before the
    /// burst fired, so the pill appeared to pass through the mirror and then
    /// explode.
    ///
    /// Checked by walking the capsule's outline and taking the closest point
    /// to the disc centre, rather than by re-running the support function the
    /// code uses — otherwise this only proves the formula equals itself.
    func testEachHabitIsTangentToTheCircleWhenItBursts() {
        let radius = OnYourTermsArt.disc / 2
        for habit in OnYourTermsArt.habits {
            let centre = OnYourTermsArt.contactOffset(habit)
            var nearest = CGFloat.greatestFiniteMagnitude
            // The capsule as its two end-circles swept along the long axis.
            let a = habit.width / 2 - OnYourTermsArt.pillHeight / 2
            let b = OnYourTermsArt.pillHeight / 2
            let axis = OnYourTermsArt.unit(habit.tilt)
            for step in -100...100 {
                let s = a * CGFloat(step) / 100
                let spine = CGPoint(x: centre.width + axis.dx * s,
                                    y: centre.height + axis.dy * s)
                nearest = min(nearest, hypot(spine.x, spine.y) - b)
            }
            XCTAssertEqual(nearest, radius, accuracy: 0.5,
                           "\(habit.text) is \(nearest - radius)pt from tangent")
        }
    }

    /// What actually governs the stopping distance is **alignment, not
    /// width**: the same pill coming in end-on has to stop further out than
    /// one arriving broadside, because its end cap reaches ahead of it. My
    /// first attempt at this test asserted "wider stops further out" and
    /// failed — "dopamine addiction" is the widest habit and stops nearest,
    /// because it arrives almost flat against the circle.
    func testArrivingEndOnStopsFurtherOutThanBroadside() {
        let endOn = OnYourTermsArt.Habit(text: "x", width: 120, angle: 0, tilt: 0,
                                         approach: 0, delay: 0)
        let broadside = OnYourTermsArt.Habit(text: "x", width: 120, angle: 0, tilt: 90,
                                             approach: 0, delay: 0)
        XCTAssertGreaterThan(OnYourTermsArt.contactDistance(endOn),
                             OnYourTermsArt.contactDistance(broadside))
        // Broadside, only the pill's half-height stands between spine and rim.
        XCTAssertEqual(OnYourTermsArt.contactDistance(broadside),
                       OnYourTermsArt.disc / 2 + OnYourTermsArt.pillHeight / 2,
                       accuracy: 0.01)
    }

    /// The grid has to sit inside the disc with room to spare, or the circle
    /// stops reading as something *holding* the apps and starts reading as
    /// something stuffed with them. The inscribed square is the hard limit —
    /// past it the corner tiles cross the rim — and the mockup leaves about
    /// 8% of clearance inside that.
    func testTheGridSitsInsideTheMirrorWithRoomToSpare() {
        let inscribed = OnYourTermsArt.disc / 2 * sqrt(2)
        XCTAssertLessThan(OnYourTermsArt.innerGridSpan, inscribed,
                          "the corner tiles cross the disc's rim")
        XCTAssertLessThan(OnYourTermsArt.innerGridSpan, inscribed * 0.95,
                          "the grid fills the disc to its edge and looks cramped")
    }

    /// The design box has to contain the disc and all three pills, or the
    /// drawing crops. Derived from them, so this is really a guard on the
    /// derivation.
    func testTheClosingPageBoxContainsEverything() {
        let size = OnYourTermsArt.designSize
        let centre = OnYourTermsArt.discCentre
        let r = OnYourTermsArt.disc / 2
        XCTAssertGreaterThanOrEqual(centre.x - r, -0.01)
        XCTAssertGreaterThanOrEqual(centre.y - r, -0.01)
        for habit in OnYourTermsArt.habits {
            let o = OnYourTermsArt.contactOffset(habit)
            let minX = centre.x + o.width - habit.width / 2
            let maxX = centre.x + o.width + habit.width / 2
            let minY = centre.y + o.height - OnYourTermsArt.pillHeight / 2
            let maxY = centre.y + o.height + OnYourTermsArt.pillHeight / 2
            XCTAssertGreaterThanOrEqual(minX, -0.01, "\(habit.text) off the left")
            XCTAssertGreaterThanOrEqual(minY, -0.01, "\(habit.text) off the top")
            XCTAssertLessThanOrEqual(maxX, size.width + 0.01, "\(habit.text) off the right")
            XCTAssertLessThanOrEqual(maxY, size.height + 0.01, "\(habit.text) off the bottom")
        }
    }

    #if canImport(UIKit)
    /// The pinned widths are what the tangency arithmetic runs on, so they
    /// have to be what the font actually produces. Edit a habit's words and
    /// this is what tells you the geometry moved with them.
    func testThePinnedHabitWidthsMatchTheFont() {
        let font = roundedFont(12, .semibold)
        for habit in OnYourTermsArt.habits {
            let measured = (habit.text as NSString)
                .size(withAttributes: [.font: font]).width + 28
            XCTAssertEqual(habit.width, measured, accuracy: 1.0,
                           "\(habit.text) is pinned at \(habit.width) but measures \(measured)")
        }
    }
    #endif

    // MARK: - The headlines break where the mockups break

    /// Every headline is two authored lines, and the break is part of the
    /// copy: "Find your patterns." and its punchline belong on separate lines,
    /// and "Your apps," reads as a different sentence if it runs on. Pinned
    /// verbatim so a reflow or an edit has to come here and be argued with.
    ///
    /// The first one no longer matches its mockup, deliberately: it breaks on
    /// the phrase rather than where the mockup's line ran out.
    func testHeadlinesBreakExactlyAsDrawn() {
        XCTAssertEqual(OnboardingPage.mirror.headline,
                       "Put a mirror\nin front of any app")
        XCTAssertEqual(OnboardingPage.reflect.headline,
                       "Reflect for a moment\neach time you open it")
        XCTAssertEqual(OnboardingPage.patterns.headline,
                       "Find your patterns.\nEven the sneaky ones ;)")
        XCTAssertEqual(OnboardingPage.terms.headline,
                       "Your apps,\non your terms.")
    }

    /// Two lines each, never three: the layout reserves room for two, and a
    /// third pushes the art off the top of the page.
    func testEveryHeadlineIsExactlyTwoLines() {
        for page in OnboardingPage.allCases {
            XCTAssertEqual(page.headline.components(separatedBy: "\n").count, 2,
                           "\(page) is not two lines")
            XCTAssertFalse(page.spokenHeadline.contains("\n"),
                           "VoiceOver would read \(page)'s break as a pause")
        }
    }

    // MARK: - The illustrations' text fits the boxes they are drawn in

    #if canImport(UIKit)
    /// Each authored line has to fit the narrowest phone at the headline's own
    /// font, or it wraps to a third line and the page rebalances around it —
    /// which is the fault that started this whole thread. The check is on the
    /// *lines*, not the string, because the breaks are authored.
    func testEveryHeadlineLineFitsTheNarrowestPhone() {
        let available = 375 - Tokens.gutter * 2   // SE and 13 mini
        let font = roundedFont(22, .semibold)               // .amHeadline
        for page in OnboardingPage.allCases {
            for line in page.headline.components(separatedBy: "\n") {
                let width = (line as NSString).size(withAttributes: [.font: font]).width
                XCTAssertLessThanOrEqual(width, available,
                                         "\u{201C}\(line)\u{201D} needs \(width)pt of \(available)")
            }
        }
    }

    /// The mockups' box widths were measured off a tight grotesque; this app
    /// sets SF Rounded, which is about 16% wider at the same size. Trusting
    /// the mockup's 281 shipped a third quote reading "gotta check on my work
    /// neme…" on a real phone.
    ///
    /// These assertions measure the real font, so the box and the words can
    /// never drift apart again — including if someone edits the copy.
    private func roundedFont(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let d = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: d, size: size)
    }

    /// Width **and its swing**. The first version of this checked the capsule
    /// alone, which is not the thing that has to fit: each quote is offset off
    /// centre to make the three converge, so the real extent is half the
    /// capsule plus that offset. Lengthening a quote to "watching some content
    /// while I wait" slid it past the right edge while this test still passed.
    func testEveryQuoteBubbleFitsTheReflectPageBoxIncludingItsSwing() {
        let box = OnboardingPage.reflect.artDesignSize.width
        let font = roundedFont(17)
        for quote in ReflectArt.quotes {
            let bubble = (quote.text as NSString)
                .size(withAttributes: [.font: font]).width + ReflectArt.bubbleInset * 2
            let extent = (bubble / 2 + abs(quote.offset)) * 2
            XCTAssertLessThanOrEqual(extent, box,
                                     "\(quote.text) swings to \(extent)pt in a \(box)pt box")
        }
    }

    /// The sparks are hand-placed while everything around them is laid out by
    /// a stack, so a change to a capsule height or the box width slides the
    /// composition out from under them. It happened: after the box widened,
    /// one spark ended up behind the middle capsule, blinking at its edge.
    func testNoSparkSitsUnderTheArtwork() {
        let box = OnboardingPage.reflect.artDesignSize
        let l = ReflectArt.layout(in: box)
        for (index, spark) in ReflectArt.sparks.enumerated() {
            let dot = CGRect(x: spark.at.x - 3, y: spark.at.y - 3, width: 6, height: 6)
            for (n, capsule) in l.capsules.enumerated() {
                XCTAssertFalse(capsule.intersects(dot),
                               "spark \(index) is behind capsule \(n)")
            }
            XCTAssertFalse(l.disc.intersects(dot), "spark \(index) is under the disc")
            // The arcs only occupy the upper half of their circle.
            let upperArcs = CGRect(x: l.arcs.minX, y: l.arcs.minY,
                                   width: l.arcs.width, height: l.arcs.height / 2)
            XCTAssertFalse(upperArcs.intersects(dot), "spark \(index) is on the arcs")
            XCTAssertTrue(CGRect(origin: .zero, size: box).contains(dot),
                          "spark \(index) is outside the drawing")
        }
    }

    /// A shimmer, not a switch. The 0.2 → 1.0 swing this replaces read as a
    /// fault indicator on a 4pt dot rather than as light.
    func testTheSparksShimmerRatherThanBlink() {
        let samples = stride(from: 0.0, through: 4.2, by: 0.05)
            .map { OnboardingMotion.twinkle($0, duration: 4.2).opacity }
        let low = samples.min() ?? 0, high = samples.max() ?? 1
        XCTAssertGreaterThan(low, 0.25, "the dim end is too dark; it reads as off")
        XCTAssertLessThan(high - low, 0.6, "the swing is too wide to read as a shimmer")
    }

    /// The capsules step inward as they near the disc, which is what makes the
    /// three read as converging rather than as a stack.
    func testTheQuotesSwingLessAsTheyApproachTheMic() {
        let swings = ReflectArt.quotes.map { abs($0.offset) }
        for (a, b) in zip(swings, swings.dropFirst()) {
            XCTAssertGreaterThan(a, b, "the quotes stop converging")
        }
    }

    func testTheInsightPillFitsThePatternsPageBox() {
        let box = OnboardingPage.patterns.artDesignSize.width
        let pill = (PatternsArt.insight as NSString)
            .size(withAttributes: [.font: roundedFont(12, .semibold)]).width
            + PatternsArt.pillInset * 2
        XCTAssertLessThanOrEqual(pill, box, "the insight needs \(pill)pt in a \(box)pt box")
    }

    /// The reference box has to cover the widest illustration, or that one is
    /// scaled down relative to the others and the set stops being coherent.
    func testTheArtReferenceCoversEveryDesignSize() {
        for page in OnboardingPage.allCases {
            XCTAssertLessThanOrEqual(page.artDesignSize.width,
                                     OnboardingLayout.artReference.width, "\(page) width")
            XCTAssertLessThanOrEqual(page.artDesignSize.height,
                                     OnboardingLayout.artReference.height, "\(page) height")
        }
    }
    #endif

    // MARK: - The step survives the trip to Shortcuts

    /// The whole reason the step is persisted: the setup page sends the user
    /// out to Shortcuts, and iOS may kill the app while they are gone.
    func testTheStepAndItsTargetRoundTripThroughDefaults() {
        let progress = OnboardingProgress.shared
        defer { progress.restart() }

        let id = UUID()
        progress.advance(to: .setup)
        progress.setupTargetId = id

        XCTAssertEqual(UserDefaults.standard.string(forKey: "firstRun.step"), "setup")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "firstRun.setupTargetId"),
                       id.uuidString)
    }

    /// `String`-backed on purpose. A raw value that means something cannot be
    /// silently renumbered by inserting a case — which an `Int`-backed enum
    /// would do, resuming a user at the wrong screen after an update.
    func testStepRawValuesAreExactlyThese() {
        XCTAssertEqual(OnboardingProgress.Step.carousel.rawValue, "carousel")
        XCTAssertEqual(OnboardingProgress.Step.pickApp.rawValue, "pickApp")
        XCTAssertEqual(OnboardingProgress.Step.setup.rawValue, "setup")
        XCTAssertEqual(OnboardingProgress.Step.allCases.count, 3)
    }

    /// A value written by a build with a different vocabulary must clamp to
    /// the start rather than trap. `Step.init(rawValue:)` is what the class
    /// uses on load, so this pins the behaviour it depends on.
    func testAnUnknownStoredStepClampsToTheCarousel() {
        XCTAssertNil(OnboardingProgress.Step(rawValue: "demo"),
                     "an unknown raw value must not resolve, so load falls back")
    }

    func testRestartRewindsEverything() {
        let progress = OnboardingProgress.shared
        progress.advance(to: .setup)
        progress.setupTargetId = UUID()
        progress.completed = true

        progress.restart()

        XCTAssertEqual(progress.step, .carousel)
        XCTAssertNil(progress.setupTargetId)
        XCTAssertFalse(progress.completed)
    }
}

import XCTest
import SwiftData
@testable import ImpulseMirror

/// The flow's non-visual contracts (0072): the step that has to survive the
/// trip to Shortcuts, and the one place a Mirror gets created.
@MainActor
final class OnboardingFlowTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV4.self),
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

    /// An app that changed address (0088: Apple News died as `applenews://`
    /// and returned as a universal link) must adopt the user's existing row —
    /// same UUID, address healed forward — never mint a second Target beside
    /// it. `formerSchemes` is the bridge; a Shortcuts automation pins the
    /// original UUID forever (0065).
    func testTrackingARekeyedAppAdoptsTheOldRowAndHealsItsAddress() throws {
        let ctx = try makeContext()
        let appleNews = try entry("Apple News")
        let old = try XCTUnwrap(appleNews.formerSchemes.first)
        let veteran = Target(displayName: "Apple News", urlScheme: old)
        veteran.isTracked = false
        ctx.insert(veteran)
        try ctx.save()
        let id = veteran.id

        let adopted = MirrorCreation.track(appleNews, in: ctx)

        XCTAssertEqual(adopted.id, id, "a rekey must not orphan the pinned UUID")
        XCTAssertEqual(adopted.urlScheme, appleNews.scheme,
                       "the dead address should be healed to the live one")
        XCTAssertTrue(adopted.isTracked)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 1,
                       "a second Apple News was created beside the user's own")
    }

    /// The tap path a rekeyed row actually takes (0088 review): the catalog
    /// list claims it, so the tap goes through `retrack`, never `track` — the
    /// heal has to live there too.
    func testRetrackingARekeyedRowHealsItsAddress() throws {
        let ctx = try makeContext()
        let appleNews = try entry("Apple News")
        let veteran = Target(displayName: "Apple News",
                             urlScheme: try XCTUnwrap(appleNews.formerSchemes.first))
        veteran.isTracked = false
        ctx.insert(veteran)
        try ctx.save()
        let id = veteran.id

        MirrorCreation.retrack(veteran, in: ctx)

        XCTAssertEqual(veteran.id, id)
        XCTAssertEqual(veteran.urlScheme, appleNews.scheme,
                       "retrack must heal a rekeyed address; it is the only tap path such a row takes")
        XCTAssertTrue(veteran.isTracked)
    }

    /// And a grandfathered custom row keeps its own address through `retrack`
    /// — healing keys on the catalog's former addresses, never on names.
    func testRetrackingACustomRowLeavesItsAddressAlone() throws {
        let ctx = try makeContext()
        let custom = Target(displayName: "Apple News", urlScheme: "mynews://")
        ctx.insert(custom)
        try ctx.save()

        MirrorCreation.retrack(custom, in: ctx)

        XCTAssertEqual(custom.urlScheme, "mynews://")
    }

    /// A pre-0059 custom app may carry a catalog app's *name* while having its
    /// own scheme — the catalog list grandfathers it by scheme, so it gets its
    /// own row. Tapping that row must revive that target, not mint a fresh one
    /// from the catalog entry that happens to share its name.
    func testRetrackingAGrandfatheredAppDoesNotDuplicateACatalogOne() throws {
        let ctx = try makeContext()
        // Same display name as the catalog's Reddit, different scheme.
        let custom = Target(displayName: "Reddit", urlScheme: "myreddit://")
        custom.isTracked = false
        ctx.insert(custom)
        try ctx.save()

        MirrorCreation.retrack(custom, in: ctx)

        XCTAssertTrue(custom.isTracked)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 1,
                       "a second Reddit was created beside the user's own")
        XCTAssertEqual(custom.urlScheme, "myreddit://", "its scheme was overwritten")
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

    /// Page height after the carousel's own chrome. Reads the real constant
    /// rather than restating it — the numbers behind it were hardcoded here
    /// once and drifted the moment the bar was rebuilt.
    private func pageHeight(_ d: (name: String, w: CGFloat, h: CGFloat,
                                  top: CGFloat, bottom: CGFloat)) -> CGFloat {
        d.h - d.top - d.bottom - OnboardingLayout.bottomZone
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

    /// Every drawing has to fit **above** the shared bottom line, because that
    /// line is where they all end and the headline hangs a fixed distance
    /// below it.
    ///
    /// The alignment itself is not asserted here, and cannot be: it is
    /// `ScaledArt`'s `.frame(alignment: .bottom)` and `scaleEffect(anchor:
    /// .bottom)`, which are layout properties no unit test can observe. This
    /// test previously *claimed* to check it by comparing a variable against
    /// the value it had just been assigned — an assertion that could not fail,
    /// guarding the branch's central layout invariant. Better to check the
    /// half that is checkable and be honest about the other half.
    func testEveryIllustrationFitsAboveTheSharedBottomLine() {
        for d in Self.devices {
            let band = pageHeight(d) * OnboardingLayout.artBand
            let scale = OnboardingLayout.artScale(
                availableWidth: d.w - Tokens.gutter * 2, bandHeight: band)
            for page in OnboardingPage.allCases {
                XCTAssertLessThanOrEqual(page.artDesignSize.height * scale, band + 0.5,
                                         "\(page) overflows its band on \(d.name)")
            }
        }
    }

    /// The headline is the drawing's caption, not a third element floating
    /// between it and the dots. That only holds while the gap above it stays
    /// well under the space below it — the property that broke in both
    /// directions while this was being tuned.
    func testTheHeadlineStaysAttachedToTheArt() {
        let twoLineHeadline: CGFloat = 56
        for d in Self.devices {
            let page = pageHeight(d)
            let above = page * OnboardingLayout.artToHeadline
            let below = page - (page * (OnboardingLayout.artTopBand
                                        + OnboardingLayout.artBand
                                        + OnboardingLayout.artToHeadline) + twoLineHeadline)
            XCTAssertLessThan(above, below,
                              "the headline is closer to the dots than to the art on \(d.name)")
            XCTAssertLessThan(above / below, 0.75,
                              "the headline is drifting free of the art on \(d.name)")
        }
    }

    /// Where the composition sits on the screen, against the proportion hero
    /// onboarding generally uses: the art centred around 40–50% of the screen
    /// and the headline beginning in the 58–72% band. Outside that it reads as
    /// either an unfinished screen or a caption floating over a void, and both
    /// have shipped on this branch.
    func testTheCompositionSitsWhereHeroOnboardingSits() {
        let twoLineHeadline: CGFloat = 56
        for d in Self.devices {
            let page = pageHeight(d)
            let bandBottom = page * (OnboardingLayout.artTopBand + OnboardingLayout.artBand)
            let scale = OnboardingLayout.artScale(
                availableWidth: d.w - Tokens.gutter * 2,
                bandHeight: page * OnboardingLayout.artBand)
            // The shortest drawing, which sits highest under bottom alignment.
            let shortest = (OnboardingPage.allCases.map(\.artDesignSize.height).min() ?? 0) * scale
            let artCentre = (bandBottom - shortest / 2 + d.top) / d.h
            XCTAssertTrue((0.35...0.52).contains(artCentre),
                          "art centre at \(Int(artCentre * 100))% on \(d.name)")

            let headline = (page * (OnboardingLayout.artTopBand + OnboardingLayout.artBand
                                    + OnboardingLayout.artToHeadline) + d.top) / d.h
            XCTAssertTrue((0.55...0.74).contains(headline),
                          "headline starts at \(Int(headline * 100))% on \(d.name)")
            XCTAssertLessThan(headline + twoLineHeadline / d.h, 0.82,
                              "the headline runs into the dots on \(d.name)")
        }
    }

    /// The bar holding the dots and the capsule never changes height, which is
    /// what keeps the headline on the same line when the capsule appears on the
    /// last page.
    func testTheBottomBarHeightCoversDotsAndCapsule() {
        XCTAssertEqual(OnboardingLayout.bottomZone,
                       OnboardingLayout.dotsHeight
                       + OnboardingLayout.dotsToCapsule
                       + OnboardingLayout.capsuleZone,
                       accuracy: 0.001)
        XCTAssertGreaterThan(OnboardingLayout.capsuleZone, Tokens.primaryHeight,
                             "the capsule needs room beneath it as well as its own height")
        XCTAssertGreaterThanOrEqual(OnboardingLayout.dotsToCapsule, 20,
                                    "the dots are crowding the capsule")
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

    /// The page arrives one thing at a time. The capsule rises and the dots
    /// lift over about 0.2s; nothing may burst on top of that, and a habit
    /// used to at 0.57s.
    func testNothingBurstsWhileTheCapsuleIsStillArriving() {
        let count = OnYourTermsArt.habits.count
        let settled = 0.4        // comfortably past Motion.response's 0.22
        for index in 0..<count {
            for step in 0...Int(settled * 100) {
                let f = OnboardingMotion.habitFrame(Double(step) / 100,
                                                    index: index, of: count)
                XCTAssertEqual(f.pillOpacity, 0, accuracy: 0.001,
                               "habit \(index) is on screen while the capsule arrives")
                XCTAssertEqual(f.particleOpacity, 0, accuracy: 0.001,
                               "habit \(index) is bursting while the capsule arrives")
            }
        }
    }

    /// But not so held back that the circle sits there doing nothing. The
    /// first habit should be visible within a couple of seconds of landing.
    func testTheFirstHabitArrivesPromptlyAfterThat() {
        let count = OnYourTermsArt.habits.count
        let firstVisible = stride(from: 0.0, through: 4.0, by: 0.02).first { t in
            (0..<count).contains { OnboardingMotion.habitFrame(t, index: $0, of: count)
                    .pillOpacity > 0.5 }
        }
        let t = try? XCTUnwrap(firstVisible)
        XCTAssertNotNil(t, "no habit appears in the first four seconds")
        XCTAssertLessThan(t ?? 99, 2.0, "the circle sits empty too long")
        XCTAssertGreaterThan(t ?? 0, OnboardingMotion.burstLeadIn,
                             "a habit beat the lead-in")
    }

    /// Evenly spaced, and — the part that matters — measured through the same
    /// call the drawing makes.
    ///
    /// This used to read a `burstDelays` array of literals while the habits
    /// carried their own copy, so shortening the cycle from 6.6 to 5.4 left
    /// bursts 2.2s, 2.2s and 1.0s apart with the test still green. Asking
    /// `burstDelay` for each habit's index is the only version that can fail
    /// when the drawing is wrong.
    func testTheHabitsBurstEvenlyAroundTheCycle() {
        let count = OnYourTermsArt.habits.count
        let delays = (0..<count).map { OnboardingMotion.burstDelay($0, of: count) }
        XCTAssertEqual(delays.first, 0, "the first habit should start the cycle")
        for (a, b) in zip(delays, delays.dropFirst()) {
            XCTAssertEqual(b - a, OnboardingMotion.burstCycle / Double(count),
                           accuracy: 0.001, "bursts are not evenly spaced")
        }
        // And the last gap — cycle end back round to the first — matches too.
        let wrap = OnboardingMotion.burstCycle - (delays.last ?? 0)
        XCTAssertEqual(wrap, OnboardingMotion.burstCycle / Double(count), accuracy: 0.001,
                       "the gap across the seam is uneven")
    }

    /// Still is not "the animation at zero" — `zap` at zero is *hidden*, so a
    /// Reduce Motion or off-screen page rendered from a zero clock would show
    /// three invisible pills and no habits at all.
    func testTheStillFrameShowsEveryHabit() {
        let count = OnYourTermsArt.habits.count
        for index in 0..<count {
            let rest = OnboardingMotion.habitFrame(nil, index: index, of: count)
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

    /// The connect story (0078, whimsy pass) plays in order: the first wave
    /// travels left to right, the mirror takes its moment, and only then
    /// does the second wave carry on — because a pulse with no direction is
    /// the twinkle 0072 cut, and a moment with no cause would be too.
    func testTheConnectStoryPlaysInOrder() {
        let period = OnboardingMotion.connectCycle
        let peaks = (0..<6).map { index -> Double in
            var bestT = 0.0, best = -1.0
            for step in 0...2400 {
                let t = Double(step) / 2400 * period
                let v = OnboardingMotion.connectDot(t, index: index, of: 6)
                if v > best { best = v; bestT = t }
            }
            XCTAssertEqual(best, 1, accuracy: 0.01,
                           "dot \(index) never reaches full strength")
            return bestT
        }
        for (a, b) in zip(peaks, peaks.dropFirst()) {
            XCTAssertGreaterThan(b, a, "the wave should move right, dot by dot")
        }
        XCTAssertLessThan(peaks[5] - peaks[0], period)

        // The mirror's sheen sits BETWEEN the waves: light starts crossing
        // after the first wave's last dot and finishes before the second
        // wave's first, or the pause the choreography is about never reads.
        let crossing = (0...2400).map { Double($0) / 2400 * period }
            .filter { OnboardingMotion.connectSheen($0) != nil }
        XCTAssertFalse(crossing.isEmpty, "the sheen never arrives")
        XCTAssertGreaterThan(crossing.first ?? 0, peaks[2],
                             "the sheen jumps the first wave")
        XCTAssertLessThan(crossing.last ?? .infinity, peaks[3],
                          "the sheen lags into the second wave")
    }

    /// Still, the connect diagram is plain — the mockup's own static frame —
    /// and mid-cycle there is a real stretch with nothing moving at all.
    func testTheConnectStoryRestsPlainAndFallsSilent() {
        for index in 0..<6 {
            XCTAssertEqual(OnboardingMotion.connectDot(nil, index: index, of: 6), 0,
                           "a still dot carries no pulse")
        }
        XCTAssertNil(OnboardingMotion.connectSheen(nil),
                     "glass at rest does not shine")

        let period = OnboardingMotion.connectCycle
        let allQuiet = (0...840).map { Double($0) / 840 * period }
            .filter { t in
                (0..<6).allSatisfy {
                    OnboardingMotion.connectDot(t, index: $0, of: 6) == 0
                } && OnboardingMotion.connectSheen(t) == nil
            }
        XCTAssertGreaterThan(Double(allQuiet.count) / 841, 0.05,
                             "each cycle should end in real silence, not "
                             + "crossfade into the next")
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

    /// A loop has to return to where it began, or it jumps every cycle. The
    /// ripple is exempt: it is silent across its seam by design, so there is
    /// nothing to match up.
    func testTheLoopsAreContinuousAcrossTheirSeam() {
        let d = 3.0
        XCTAssertEqual(OnboardingMotion.float(0, duration: d),
                       OnboardingMotion.float(d * 2 - 0.001, duration: d),
                       accuracy: 0.05)
        XCTAssertEqual(OnboardingMotion.ripple(d - 0.001, duration: d).opacity, 0,
                       "the ripple ends its cycle already faded out")
    }

    // MARK: - The sheen on the mirror pane

    /// The sheen returns, but rarely: it is a reminder that the pane is glass,
    /// not a shimmer. If it is running most of the time it has become a loop.
    func testTheSheenRepeatsAndIsMostlyAbsent() {
        let window = Array(stride(from: 0.0, through: 20.0, by: 0.02))
        let sweeping = window.filter { OnboardingMotion.mirrorSheen($0) != nil }
        XCTAssertFalse(sweeping.isEmpty, "the sheen never runs")
        XCTAssertLessThan(Double(sweeping.count) / Double(window.count), 0.35,
                          "the sheen is on so often it reads as a loop")
    }

    /// It crosses the pane in one direction and leaves; it does not slide back.
    func testTheSheenCrossesInOneSweep() {
        let sweep = stride(from: 0.0, to: OnboardingMotion.sheenSweep, by: 0.02)
            .compactMap { OnboardingMotion.mirrorSheen(OnboardingMotion.sheenFirst + $0) }
        XCTAssertGreaterThan(sweep.count, 10)
        for (a, b) in zip(sweep, sweep.dropFirst()) {
            XCTAssertLessThanOrEqual(a, b, "the sheen reverses mid-sweep")
        }
        XCTAssertLessThan(sweep.first ?? 1, 0.05, "it should enter from the edge")
        XCTAssertGreaterThan(sweep.last ?? 0, 0.95, "and leave by the far one")
    }

    /// The page does not arrive already shining.
    func testNoSheenOnArrival() {
        XCTAssertNil(OnboardingMotion.mirrorSheen(0))
        XCTAssertGreaterThan(OnboardingMotion.sheenFirst, 0.5,
                             "the first sweep is too early to be noticed as one")
    }

    /// Still is no sweep — but the pane itself is not animated at all, so a
    /// still page still shows the mirror. That is the fact this page teaches,
    /// and it has to survive Reduce Motion.
    func testNothingSweepsWhenStill() {
        XCTAssertNil(OnboardingMotion.mirrorSheen(nil))
    }

    // MARK: - The disc's sheen, placed between the bursts

    /// `OnboardingMotion` times the sheen against the burst rhythm, and cannot
    /// see how many habits there are. If the drawing ever gains a fourth, the
    /// spacing changes and the sheen quietly stops landing in the gap — with
    /// nothing else failing, because the light still sweeps and the pills still
    /// burst. This is the tripwire.
    func testTheMotionKnowsHowManyHabitsThereAre() {
        XCTAssertEqual(OnboardingMotion.habitCount, OnYourTermsArt.habits.count)
    }

    /// Every burst instant, from the first one out to a couple of sheen cycles.
    private var burstTimes: [Double] {
        stride(from: OnboardingMotion.firstBurst, through: 40.0,
               by: OnboardingMotion.burstSpacing).map { $0 }
    }

    /// The derivation, checked against the curves themselves rather than
    /// trusted: at `firstBurst`, habit 0 really is at the instant of contact.
    func testTheFirstBurstIsWhereTheArithmeticSaysItIs() {
        let f = OnboardingMotion.habitFrame(OnboardingMotion.firstBurst, index: 0, of: 3)
        XCTAssertEqual(f.pillOpacity, 1, accuracy: 0.01,
                       "the pill should still be whole on the frame it touches")
        XCTAssertEqual(f.drift, 0, accuracy: 0.01, "and it should have arrived")
        let after = OnboardingMotion.habitFrame(OnboardingMotion.firstBurst + 0.1,
                                                index: 0, of: 3)
        XCTAssertGreaterThan(after.particleOpacity, 0.5, "and be bursting a blink later")
    }

    /// The ask (Ananta, 2026-08-16): the sheen goes in the blank space between
    /// the pill cycles. It cannot avoid the bursts entirely — the sweep is
    /// longer than the gap — so what is asserted is that the part anyone sees,
    /// the middle of the band, is clear of them.
    func testTheDiscSheenSweepsThroughTheQuiet() {
        let first = OnboardingMotion.discSheenFirst
        let sweep = OnboardingMotion.discSheenSweep
        for cycle in 0..<3 {
            let start = first + Double(cycle) * OnboardingMotion.discSheenPeriod
            // The central 60%, where a feathered band is actually bright.
            let visible = (start + sweep * 0.2)...(start + sweep * 0.8)
            for burst in burstTimes where visible.contains(burst) {
                XCTFail("a burst at \(burst)s lands inside sweep \(cycle)'s bright "
                        + "middle \(visible) — the sheen is back on top of the pills")
            }
        }
    }

    /// And it stays there. The period is a whole number of burst intervals for
    /// exactly this reason; anything else drifts through the rhythm and lands
    /// on a burst sooner or later, which is what the loop above would only
    /// catch by luck.
    func testTheDiscSheenIsLockedToTheBurstRhythm() {
        let ratio = OnboardingMotion.discSheenPeriod / OnboardingMotion.burstSpacing
        XCTAssertEqual(ratio, ratio.rounded(), accuracy: 0.0001,
                       "the sheen period must be a whole number of burst intervals")
    }

    /// The sweep has to fit the gap it is aimed at, or centring it is cosmetic.
    /// A tenth of a second of overhang at each end is the tolerance: those are
    /// the band's transparent tails.
    func testTheSweepIsNoLongerThanTheQuietItSitsIn() {
        let gap = OnboardingMotion.burstSpacing
            - OnboardingMotion.burstCycle * (OnboardingMotion.burstEnd
                                             - OnboardingMotion.contact)
        XCTAssertLessThan(OnboardingMotion.discSheenSweep, gap + 0.25,
                          "the sweep is wider than the quiet between two bursts")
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

    /// And the puff happens *there* — on the rim, at the point that touched —
    /// rather than at the pill's centre, which for the widest habit is 50pt
    /// back and made the break and the puff look like two events (Ananta,
    /// 2026-08-16).
    ///
    /// Same method as the tangency test, and for the same reason: walk the
    /// outline, find the genuinely closest point, and check the code landed on
    /// it. Re-deriving it with the code's own projection would prove nothing.
    func testTheBurstHappensWhereThePillTouched() {
        let radius = OnYourTermsArt.disc / 2
        for habit in OnYourTermsArt.habits {
            let centre = OnYourTermsArt.contactOffset(habit)
            let a = habit.width / 2 - OnYourTermsArt.pillHeight / 2
            let b = OnYourTermsArt.pillHeight / 2
            let axis = OnYourTermsArt.unit(habit.tilt)

            var closest = CGPoint.zero
            var best = CGFloat.greatestFiniteMagnitude
            for step in -400...400 {
                let s = a * CGFloat(step) / 400
                let spine = CGPoint(x: centre.width + axis.dx * s,
                                    y: centre.height + axis.dy * s)
                let d = hypot(spine.x, spine.y)
                guard d < best else { continue }
                best = d
                // In from the spine by the cap radius, along its own ray: the
                // point of the capsule's surface nearest the disc centre.
                closest = CGPoint(x: spine.x * (d - b) / d, y: spine.y * (d - b) / d)
            }

            let burst = OnYourTermsArt.burstOffset(habit)
            XCTAssertEqual(hypot(burst.width, burst.height), radius, accuracy: 0.01,
                           "\(habit.text) bursts off the circle entirely")
            XCTAssertEqual(burst.width, closest.x, accuracy: 0.6, habit.text)
            XCTAssertEqual(burst.height, closest.y, accuracy: 0.6, habit.text)

            // Worth having, because it is the whole point: the burst is not at
            // the pill's middle. If these ever coincide the fix has been undone.
            XCTAssertGreaterThan(hypot(burst.width - centre.width,
                                       burst.height - centre.height), 10,
                                 "\(habit.text) bursts at its own centre again")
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
                                         approach: 0)
        let broadside = OnYourTermsArt.Habit(text: "x", width: 120, angle: 0, tilt: 90,
                                             approach: 0)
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
    ///
    /// The padding is **asked for**, not restated. This added its own `28`
    /// while the drawing padded by `14` a side, so the one edit this test
    /// cannot afford to miss — a change to the padding — left the pinned
    /// widths wrong and this assertion green.
    /// VoiceOver hears the pills that are actually drawn. This label was
    /// hand-typed and named "brain rot" and "doomscrolling" — one word that
    /// had been replaced and one that was never on the pill.
    func testTheTermsSpokenDescriptionNamesEveryHabit() {
        for habit in OnYourTermsArt.habits {
            XCTAssertTrue(OnYourTermsArt.spokenDescription.contains(habit.text),
                          "VoiceOver never says \(habit.text)")
        }
    }

    func testThePinnedHabitWidthsMatchTheFont() {
        let font = roundedFont(12, .semibold)
        for habit in OnYourTermsArt.habits {
            let measured = (habit.text as NSString)
                .size(withAttributes: [.font: font]).width
                + OnYourTermsArt.pillInset * 2
            XCTAssertEqual(habit.width, measured, accuracy: 1.0,
                           "\(habit.text) is pinned at \(habit.width) but measures \(measured)")
        }
    }
    #endif

    // MARK: - The headlines break where the mockups break

    /// Every headline is two authored lines, and the break is part of the
    /// copy: the act and its object belong on separate lines, and page 4's two
    /// imperatives are a pair rather than one sentence that runs on. Pinned
    /// verbatim so a reflow or an edit has to come here and be argued with.
    ///
    /// The first one no longer matches its mockup, deliberately: it breaks on
    /// the phrase rather than where the mockup's line ran out.
    ///
    /// Page 3's break is load-bearing beyond taste. "Find your unconscious
    /// patterns." is ~330pt at `.amHeadline`, wider than a 375pt phone's
    /// gutter-to-gutter — and the headline is `.lineLimit(2)`, so unbroken it
    /// would wrap on a mini and not on a Pro, letting the device author the
    /// copy. `testEveryHeadlineLineFitsTheNarrowestPhone` is the arithmetic;
    /// this is the string.
    func testHeadlinesBreakExactlyAsDrawn() {
        XCTAssertEqual(OnboardingPage.mirror.headline,
                       "Put a mirror\nin front of any app.")
        XCTAssertEqual(OnboardingPage.reflect.headline,
                       "Reflect on your impulse\neach time you open it.")
        XCTAssertEqual(OnboardingPage.patterns.headline,
                       "Find your\nunconscious patterns.")
        XCTAssertEqual(OnboardingPage.terms.headline,
                       "Keep your apps.\nBreak your loops.")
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

    /// The quotes have to clear the disc and everything has to stay inside the
    /// box. Adjusting a capsule height or a gap is the easy way to break that,
    /// and the symptom is a drawing that overlaps itself on device only.
    func testTheReflectDrawingDoesNotCollideWithItself() {
        let box = OnboardingPage.reflect.artDesignSize
        let l = ReflectArt.layout(in: box)
        let bounds = CGRect(origin: .zero, size: box)
        for (n, capsule) in l.capsules.enumerated() {
            XCTAssertFalse(capsule.intersects(l.disc), "capsule \(n) overlaps the disc")
            XCTAssertTrue(bounds.contains(capsule), "capsule \(n) is outside the drawing")
        }
        XCTAssertTrue(bounds.contains(l.disc), "the disc is outside the drawing")
    }

    /// The capsules step inward as they near the disc, which is what makes the
    /// three read as converging rather than as a stack.
    func testTheQuotesSwingLessAsTheyApproachTheMic() {
        let swings = ReflectArt.quotes.map { abs($0.offset) }
        for (a, b) in zip(swings, swings.dropFirst()) {
            XCTAssertGreaterThan(a, b, "the quotes stop converging")
        }
    }

    /// The insight is two lines now, so the pill is as wide as its **widest**
    /// line rather than as its whole string. Measuring the joined text would
    /// pass a box that is far too small, since nothing ever renders on one
    /// line — and measuring only the first would miss a longer second one.
    func testTheInsightPillFitsThePatternsPageBox() {
        let box = OnboardingPage.patterns.artDesignSize.width
        let widest = PatternsArt.insightLines
            .map { ($0 as NSString)
                .size(withAttributes: [.font: roundedFont(12, .semibold)]).width }
            .max() ?? 0
        let pill = widest + PatternsArt.pillInset * 2
        XCTAssertLessThanOrEqual(pill, box, "the insight needs \(pill)pt in a \(box)pt box")
    }

    /// The authored break is the copy, not a convenience: the setup and the
    /// reversal are one line each, and a single-line insight would be the
    /// metric-voiced sentence this replaced. Pinning the count keeps
    /// `pillHeight` (sized for exactly two) honest as well.
    func testTheInsightIsTwoAuthoredLines() {
        XCTAssertEqual(PatternsArt.insightLines.count, 2)
    }

    /// The pill is a **fixed** `frame(height:)`, so unlike the width — which
    /// the design box merely has to accommodate — text taller than
    /// `pillHeight` is clipped outright rather than overflowing visibly. The
    /// width guard below would not catch it: the sentence could fit side to
    /// side and still lose its descenders.
    func testTheInsightFitsThePillHeight() {
        let line = roundedFont(12, .semibold).lineHeight
        let needed = line * CGFloat(PatternsArt.insightLines.count)
        XCTAssertLessThanOrEqual(needed, PatternsArt.pillHeight,
                                 "two lines need \(needed)pt in a "
                                 + "\(PatternsArt.pillHeight)pt pill")
    }

    /// VoiceOver hears the sentence without the authored break as a pause, and
    /// hears whatever `insight` currently says — this label was hand-typed and
    /// had already gone stale once.
    func testTheInsightSpokenDescriptionTracksTheCopy() {
        XCTAssertTrue(PatternsArt.spokenDescription.hasSuffix(
            "I muted the group chat to focus. Now I check it ten times more."))
        XCTAssertFalse(PatternsArt.spokenDescription.contains("\n"))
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

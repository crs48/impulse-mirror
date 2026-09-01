import SwiftUI

/// The onboarding illustrations' ambient motion (0072), as pure functions of
/// elapsed time.
///
/// **Why this is not `Motion`.** 0069's vocabulary is for motion the user
/// *causes* — a press, a value changing, a screen becoming another — and its
/// ruled-out list names looping and ambient motion explicitly. These
/// animations are exactly that: they run on their own, forever, on the first
/// screen of the app. That is a deliberate exception for onboarding (Ananta,
/// 2026-08-14), and it is confined here so it cannot leak: nothing outside
/// `Onboarding/` may call into this file, and no control anywhere animates
/// itself this way. 0069's list should gain a line saying so.
///
/// 0078 widened the exception by exactly one named caller:
/// `ShortcutSetupGuide`'s connect diagram (`Help/`, because the screen is
/// shared with the add-a-mirror sheet) drives its dots and the mirror's
/// moment from `connectDot`/`connectMoment` — through its own scoped
/// `TimelineView`s, so only the animating leaves rebuild per frame, not the
/// whole drawing. It is the screen onboarding ends on, teaching
/// the same lesson the illustrations do. Anything else that wants in gets
/// its own doc, not a quiet call site.
///
/// **Why functions of time rather than SwiftUI animations.** The spec is CSS
/// keyframes with per-element delays that desync deliberately — three bubbles
/// bobbing at 3.4/4.1/3.7s, three pills bursting 2.2s apart inside one 6.6s
/// cycle. Expressed as `.repeatForever` animations that is a pile of state and
/// `.delay`s whose phase drifts after the first cycle; expressed as `f(t)` it
/// is arithmetic, and arithmetic can be unit-tested. `OnboardingFlowTests`
/// checks the one property the whole slide-four effect rests on: the pill
/// arrives at the circle on the exact frame it bursts.
///
/// Timing curves match the CSS: `linear` where the spec says so (every stop
/// below is linearly interpolated), and smoothstep standing in for
/// `ease-in-out` / `ease-out`, which is imperceptibly different at these
/// durations and has no bezier solver behind it.
enum OnboardingMotion {

    // MARK: Curves

    /// 3t² − 2t³. Stands in for CSS `ease-in-out`.
    static func smoothstep(_ t: Double) -> Double {
        let c = min(max(t, 0), 1)
        return c * c * (3 - 2 * c)
    }

    /// 1 − (1−t)³. Stands in for CSS `ease-out`.
    static func easeOut(_ t: Double) -> Double {
        let c = min(max(t, 0), 1)
        return 1 - pow(1 - c, 3)
    }

    /// Where we are in a cycle, 0..<1, given a delay. Delays are applied so
    /// that elements share one clock and hold their phase relationship
    /// forever — which is what "desynced on purpose" needs.
    static func phase(_ elapsed: Double, duration: Double, delay: Double = 0) -> Double {
        guard duration > 0 else { return 0 }
        let shifted = (elapsed + delay).truncatingRemainder(dividingBy: duration)
        return (shifted < 0 ? shifted + duration : shifted) / duration
    }

    /// Linear interpolation between the two stops a phase falls between.
    /// Stops must be sorted by position.
    static func stops(_ p: Double, _ points: [(at: Double, value: Double)]) -> Double {
        guard let first = points.first else { return 0 }
        if p <= first.at { return first.value }
        for (a, b) in zip(points, points.dropFirst()) where p <= b.at {
            guard b.at > a.at else { return b.value }
            let t = (p - a.at) / (b.at - a.at)
            return a.value + (b.value - a.value) * t
        }
        return points[points.count - 1].value
    }

    // MARK: Ambient loops

    // Each loop takes an **optional** clock. `nil` means the illustration is
    // still — Reduce Motion, or an off-screen page — and every one of them
    // returns its own sensible resting frame rather than whatever `t = 0`
    // happens to be. That distinction is not cosmetic: `zap` at t = 0 is
    // *hidden*, so a still slide four rendered from a zero clock would show
    // three invisible pills.

    /// `float`: translateY(-3) → translateY(4), ease-in-out, **alternating**.
    /// One cycle is out and back, so the wall-clock period is twice `duration`.
    /// Still: level.
    static func float(_ elapsed: Double?, duration: Double, delay: Double = 0) -> CGFloat {
        guard let elapsed else { return 0 }
        let p = phase(elapsed, duration: duration * 2, delay: delay)
        let leg = p < 0.5 ? p * 2 : (1 - p) * 2
        return CGFloat(-3 + 7 * smoothstep(leg))
    }

    /// A ripple leaving a disc: a hairline ring that starts exactly on its
    /// edge, expands, thins, and fades. Still: absent — a frozen ripple is
    /// just a stray ring.
    ///
    /// This replaces a filled disc scaling from 0.6 opacity to 0, which is
    /// what the spec described and what shipped. A filled shape fading out has
    /// no edge to read; over the mic it looked like a muddy shadow rather than
    /// sound leaving (Ananta, 2026-08-14). A stroke has an edge by
    /// construction, and at a third of the opacity.
    ///
    /// It also **stops**. `quiet` is the fraction of the cycle with nothing
    /// drawn at all, so each ripple begins crisply from silence instead of
    /// crossfading into the tail of the last one — two layers half a cycle
    /// apart never let go, which is the other half of why it read as a smear.
    static func ripple(_ elapsed: Double?, duration: Double, delay: Double = 0,
                       quiet: Double = 0.4, peak: Double = 0.32,
                       spread: CGFloat = 0.42, weight: CGFloat = 1.6)
        -> (scale: CGFloat, opacity: Double, lineWidth: CGFloat) {
        guard let elapsed else { return (1, 0, 0) }
        let p = phase(elapsed, duration: duration, delay: delay)
        let active = 1 - quiet
        guard p < active, active > 0 else { return (1, 0, 0) }
        let e = easeOut(p / active)
        return (1 + spread * e, peak * (1 - e), weight * (1 - 0.7 * e))
    }

    /// The mic's ripple, deliberately stronger than the default.
    ///
    /// It can afford to be: the disc lost the shadow I had put under it, so
    /// this is now the only thing giving it presence, and there is nothing
    /// left for a heavier ring to muddy (Ananta, 2026-08-14). The mirror mark
    /// on the opening page keeps the quiet default — it still has its shadow,
    /// and it sits on the busy tile grid.
    /// A **soft band**, not a drawn line (Ananta, 2026-08-14). `weight` is the
    /// band's thickness and the call site blurs in proportion to it, so this
    /// reads as a halo leaving the disc rather than a hoop drawn around it.
    ///
    /// It stays a ring rather than becoming a filled disc, which is the whole
    /// difference from the version that read as a muddy shadow: a blurred
    /// annulus keeps a hole in the middle, so the disc's own edge is still
    /// visible through it and there is something for the eye to hold.
    static func micRipple(_ elapsed: Double?) -> (scale: CGFloat, opacity: Double,
                                                  lineWidth: CGFloat) {
        ripple(elapsed, duration: 2.6, peak: 0.42, spread: 0.58, weight: 6)
    }

    // A `twinkle` curve lived here for the gold sparks on the reflect page.
    // Both are gone (0072, Ananta): three dots with no relationship to the
    // drawing read as noise however gently they breathed, and the fault was
    // the dots rather than the curve. Nothing else twinkles, so the curve went
    // with them rather than waiting around for a caller.

    // MARK: The connect diagram (0078)

    /// One cycle of the connect story (whimsy pass, Ananta 2026-08-24): the
    /// reach travels the first gap, the mirror takes its moment — halo swell,
    /// two sparks — and only then does the wave continue out the far side,
    /// then quiet. The pause is the drawing's meaning: the mirror is where
    /// the reach stops to be asked about.
    static let connectCycle = 4.2

    // The cycle's beats, in seconds. The first wave's dot pulses centre on
    // 0.15/0.45/0.75; the mirror holds 0.9-2.05; the second wave centres on
    // 2.15/2.45/2.75; the rest is quiet.
    private static let connectDotSpacing = 0.3
    private static let connectSecondWaveStart = 2.0
    private static let connectPulseWidth = 0.35

    /// A dot's pulse, 0...1; the call site maps it onto colour. Dots 0..<n/2
    /// belong to the first gap, the rest to the second, and the second wave
    /// starts only after the mirror's moment. Still: 0 — the resting dots
    /// are the mockup's own static frame.
    static func connectDot(_ elapsed: Double?, index: Int, of count: Int) -> Double {
        guard let elapsed, count > 0 else { return 0 }
        let s = phase(elapsed, duration: connectCycle) * connectCycle
        let half = count / 2
        let center = index < half
            ? 0.15 + connectDotSpacing * Double(index)
            : connectSecondWaveStart + 0.15 + connectDotSpacing * Double(index - half)
        // Wrap-aware distance, so a pulse near the cycle seam rises and falls
        // smoothly instead of popping in mid-flank.
        let raw = abs(s - center)
        let distance = min(raw, connectCycle - raw)
        return max(0, 1 - distance / connectPulseWidth)
    }

    /// The mirror's moment between the two waves is a sheen: light crosses
    /// the disc once — the gesture that already says "mirror" on the
    /// onboarding pane and disc, chosen over sparks and a halo swell
    /// (Ananta, 2026-08-24). Position 0...1 while crossing, nil otherwise —
    /// and nil always when still, because glass at rest does not shine.
    static func connectSheen(_ elapsed: Double?) -> CGFloat? {
        guard let elapsed else { return nil }
        let s = phase(elapsed, duration: connectCycle) * connectCycle
        let start = 0.95
        let sweep = 1.0
        guard s >= start, s < start + sweep else { return nil }
        return CGFloat(smoothstep((s - start) / sweep))
    }

    // MARK: The slide-four burst
    //
    // Three curves over one cycle, each habit entering on its own schedule.
    // The whole effect depends on them agreeing about a single instant:
    // `drift` finishes arriving, then `zap` puffs and `poof` fires, both at
    // `contact`. That is what makes a habit look like it burst *on* the circle
    // rather than near it — so those two read the constant rather than
    // repeating it.

    /// The cycle every part of the burst shares. Quickened from 6.6 (Ananta,
    /// 2026-08-14) — at that pace a habit spent nearly two seconds simply
    /// sitting there before it burst.
    static let burstCycle: Double = 5.4

    /// One habit's delay: its share of the cycle, so the bursts are evenly
    /// spaced **by construction**.
    ///
    /// This was a `burstDelays` array of literals, and the literals went stale
    /// the moment the cycle changed — 0 / 2.2 / 4.4 left over from a 6.6s
    /// cycle put two bursts 2.2s apart and the third 1.0s after, which is
    /// visible. Worse, the drawing read its own copy of those numbers while
    /// the test read the array, so the test stayed green. Deriving both from
    /// the cycle removes the second copy and the way to get it wrong.
    static func burstDelay(_ index: Int, of count: Int) -> Double {
        guard count > 0 else { return 0 }
        return burstCycle * Double(index) / Double(count)
    }
    /// The instant of contact — read by the curves below, not just by the
    /// tests. It was a fourth copy of a number already written into three
    /// stops arrays, on a branch that has twice lost an animation to exactly
    /// that.
    static let contact: Double = 0.772
    /// A hair earlier: the pill has to have finished arriving *before* it
    /// bursts, not on the same frame.
    static let arrival: Double = 0.77

    /// Everything one habit pill needs to draw itself, for one frame.
    struct HabitFrame {
        var drift: CGFloat
        var pillScale: CGFloat
        var pillOpacity: Double
        var particleTravel: CGFloat
        var particleScale: CGFloat
        var particleOpacity: Double
    }

    /// How long the habits hold off after the page arrives.
    ///
    /// The capsule rises and the dots lift over about a fifth of a second, and
    /// a habit used to burst 0.57s in — three things moving at once on the
    /// page that is also asking you to tap something (Ananta, 2026-08-16). The
    /// circle now sits alone for a beat before anything comes at it, which is
    /// the better order anyway: the mirror is established, *then* it is tested.
    static let burstLeadIn: Double = 0.8

    /// Where a habit's first cycle picks up. Its own cycle spends the first
    /// 47% hidden — fine in the steady state, where the three are staggered so
    /// something is always happening, but at the start that is 2.5s of empty
    /// circle on top of the lead-in. Entering at 40% means a habit appears
    /// about a third of a second after its turn begins.
    static let burstEntryPhase: Double = 0.40

    /// Nothing drawn: before a habit's first turn comes round.
    private static let absentHabit = HabitFrame(drift: 1, pillScale: 0.92, pillOpacity: 0,
                                                particleTravel: 0, particleScale: 0.4,
                                                particleOpacity: 0)

    /// One pill's frame, or its resting state when the page is still.
    ///
    /// The resting state is **not** a phase, and that is worth stating because
    /// the obvious implementation is to pick one and it does not work: there
    /// is no instant in this cycle where a pill is both arrived and calm. It
    /// bursts the moment it arrives — that is the whole effect — so between
    /// 52% and 76% the pill is whole but still out in flight, and by the time
    /// it has landed it is already puffing. Still is assembled from the ends
    /// of different curves instead: landed, whole, nothing bursting.
    static func habitFrame(_ elapsed: Double?, index: Int, of count: Int) -> HabitFrame {
        guard let elapsed else {
            return HabitFrame(drift: 0, pillScale: 1, pillOpacity: 1,
                              particleTravel: 0, particleScale: 0.4, particleOpacity: 0)
        }
        // Each habit waits for the lead-in and then for its own turn, rather
        // than all three sharing one clock offset by their delay. Same steady
        // state — a burst every third of a cycle — but the opening is
        // sequenced instead of arriving mid-stride.
        let local = elapsed - (burstLeadIn + burstDelay(index, of: count))
        guard local >= 0 else { return absentHabit }
        let p = phase(local + burstEntryPhase * burstCycle, duration: burstCycle)
        let pill = zap(p)
        let burst = poof(p)
        return HabitFrame(drift: drift(p),
                          pillScale: pill.scale, pillOpacity: pill.opacity,
                          particleTravel: burst.travel,
                          particleScale: burst.scale, particleOpacity: burst.opacity)
    }

    /// The moment a pill has finished fading in and is simply there. Named
    /// because the sheen's timing reads it (see `quietMoment`) — the 0.47 it
    /// starts from is still a literal, since nothing outside these stops cares
    /// when the fade *begins*.
    static let pillSeated: Double = 0.52
    /// The moment the last particle has gone. Named for the same reason.
    static let burstEnd: Double = 0.84

    /// The pill: hidden, fades in, holds, then puffs up and vanishes.
    static func zap(_ p: Double) -> (scale: CGFloat, opacity: Double) {
        let opacity = stops(p, [(0, 0), (0.47, 0), (pillSeated, 1), (0.76, 1),
                                (contact, 1), (contact + 0.013, 0), (1, 0)])
        let scale = stops(p, [(0, 0.92), (0.47, 0.92), (pillSeated, 1), (0.76, 1),
                              (contact, 1.1), (contact + 0.013, 1.18), (1, 1.18)])
        return (CGFloat(scale), opacity)
    }

    /// One burst particle. `travel` is the fraction of its `(dx, dy)` covered.
    static func poof(_ p: Double) -> (travel: CGFloat, scale: CGFloat, opacity: Double) {
        let travel = stops(p, [(0, 0), (contact, 0), (0.79, 0.5), (burstEnd, 1), (1, 1)])
        let scale = stops(p, [(0, 0.4), (contact, 0.4), (0.79, 1), (burstEnd, 0.5), (1, 0.5)])
        let opacity = stops(p, [(0, 0), (contact, 0), (0.79, 1), (burstEnd, 0), (1, 0)])
        return (CGFloat(travel), CGFloat(scale), opacity)
    }

    /// The wrapper drifting in toward the circle. 1 = out at its start offset,
    /// 0 = arrived. Reaches 0 at 77%, one frame before the pill bursts.
    static func drift(_ p: Double) -> CGFloat {
        CGFloat(stops(p, [(0, 1), (0.5, 1), (arrival, 0), (1, 0)]))
    }

    // MARK: The sheen on the mirror pane
    //
    // The pane is simply there, on the chosen app, and light sweeps across it
    // now and then to say it is glass. There was a landing beat too — the pane
    // arriving oversized and settling flush — and it is gone (Ananta,
    // 2026-08-14): one gesture says it, and the sheen is the one that says
    // "mirror" rather than "something appeared".

    /// A beat before the first sweep, so the page is not already shining the
    /// instant it arrives.
    static let sheenFirst: Double = 0.8
    /// One sweep, edge to edge.
    static let sheenSweep: Double = 1.2
    /// And how often it comes back. Shortened from 4.5 (Ananta, 2026-08-14).
    /// There is a floor here worth knowing about: the sweep itself takes 1.2s,
    /// so much below ~3.5 the light is crossing more than a third of the time
    /// and starts reading as a loop rather than an occasional glint — which is
    /// the failure the mic's halos had. `testTheSheenRepeatsAndIsMostlyAbsent`
    /// holds that line.
    static let sheenPeriod: Double = 3.8

    /// Where the sheen sits across the pane, 0 to 1 — or `nil` when no sweep
    /// is running, which is most of the time and all of the time when still.
    ///
    /// The pane itself has no state here: it is always seated, at full
    /// opacity. That is also the right Reduce Motion rendering, since a tile
    /// having a mirror on it is the fact this page teaches.
    static func mirrorSheen(_ elapsed: Double?) -> CGFloat? {
        sheen(elapsed, first: sheenFirst, period: sheenPeriod, sweep: sheenSweep)
    }

    // MARK: The same sheen, on the closing page's disc
    //
    // The disc wears the pane's rim and light so it reads as glass rather than
    // as a plate the apps sit on. It cannot wear the pane's *timing*: this page
    // already bursts a pill every 1.8s, and a sweep every 3.8s on top of that
    // was too busy (Ananta, 2026-08-16).

    /// How many habits share the burst cycle, which is what sets the rhythm the
    /// sheen has to fit inside. It is the drawing's own `habits.count`, pinned
    /// here because `OnboardingMotion` cannot see the art;
    /// `OnboardingFlowTests` holds the two equal.
    static let habitCount = 3

    /// One burst every this often, once the page is up to speed.
    static var burstSpacing: Double { burstCycle / Double(habitCount) }

    /// When the first pill bursts, in seconds since the page arrived.
    ///
    /// Derived, not measured off a stopwatch: a habit's turn begins after the
    /// lead-in, its cycle is entered part-way at `burstEntryPhase`, and it
    /// bursts at `contact`. Every burst after this one is a `burstSpacing`
    /// later, evenly, forever.
    static var firstBurst: Double {
        burstLeadIn + burstCycle * (contact - burstEntryPhase)
    }

    /// The still point between two bursts, which is where the sheen goes
    /// (Ananta, 2026-08-16: "in the blank space between the pill cycles").
    ///
    /// The gap is narrower than it looks, because a burst is not over when the
    /// pill pops. Two things have to finish: that pill's particles, and the
    /// *next* pill fading in — which starts almost immediately, since a habit
    /// appears as its predecessor breaks. The later of the two ends the noise;
    /// the next burst begins it again; the middle of what is left is here.
    ///
    /// All of it derived from the burst curves, so re-timing the bursts moves
    /// the sheen with them. Hand-copied, this is precisely the number that goes
    /// stale silently — the drawing would keep shining, just no longer in the
    /// gap, and nothing would fail.
    static var quietMoment: Double {
        let particlesGone = firstBurst + burstCycle * (burstEnd - contact)
        let nextPillSeated = burstLeadIn + burstSpacing
            + burstCycle * (pillSeated - burstEntryPhase)
        let quietStart = max(particlesGone, nextPillSeated)
        return (quietStart + firstBurst + burstSpacing) / 2
    }

    /// So the sweep is centred on that still point rather than merely starting
    /// near it.
    static var discSheenFirst: Double { quietMoment - discSheenSweep / 2 }

    /// Longer than the pane's 1.2, because the disc is four times as wide: the
    /// same duration over four times the distance is a flash, and a flash is
    /// the busiest thing a drawing can do. Slowness also keeps the broad, weak
    /// band felt rather than watched — anything crossing quickly is an event
    /// however faint it is.
    ///
    /// It was 2.4, which cannot fit: the quiet between bursts is about 1.36s
    /// wide. At 1.6 the tails overhang it by a tenth of a second either side,
    /// and the tails of a feathered band are nearly transparent — everything
    /// anyone sees lands in the gap.
    static let discSheenSweep: Double = 1.6

    /// Rare, and locked to the burst rhythm. **Seven burst intervals**, so
    /// every sweep falls in the same place in the cycle that the first one
    /// did — which is the whole point of aiming at `quietMoment`. A period
    /// that was not a multiple would drift through the bursts and land on one
    /// eventually.
    ///
    /// This inverts the earlier reasoning here, which avoided a multiple so the
    /// two would never lock into step. That was right when the sheen was
    /// competing with the bursts; once it is *placed* between them, lockstep is
    /// the mechanism rather than the hazard.
    static var discSheenPeriod: Double { burstSpacing * 7 }

    /// Where the light sits across the closing page's disc.
    static func discSheen(_ elapsed: Double?) -> CGFloat? {
        sheen(elapsed, first: discSheenFirst, period: discSheenPeriod,
              sweep: discSheenSweep)
    }

    /// One sweep every `period`, `sweep` long, starting `first` after arrival.
    /// Shared so the two mirrors differ only in their numbers.
    private static func sheen(_ elapsed: Double?, first: Double,
                              period: Double, sweep: Double) -> CGFloat? {
        guard let elapsed, elapsed >= first else { return nil }
        let local = (elapsed - first).truncatingRemainder(dividingBy: period)
        guard local < sweep else { return nil }
        return CGFloat(smoothstep(local / sweep))
    }

    /// The six directions a pill scatters in, evenly around the clock.
    static let particleDirections: [CGSize] = [
        CGSize(width: 30, height: 0), CGSize(width: 15, height: 25),
        CGSize(width: -15, height: 25), CGSize(width: -30, height: 0),
        CGSize(width: -15, height: -25), CGSize(width: 15, height: -25),
    ]
}

/// Drives an illustration from a single clock, or holds it still.
///
/// Still is not a fallback — it is the correct rendering in two cases that
/// matter. **Reduce Motion**, where every loop here must stop; and **any page
/// that is not the one on screen**, because the carousel's `LazyHStack` builds
/// its neighbours and four continuously-animating pages is three too many.
///
/// The closure is handed `nil` when still, and each curve in
/// `OnboardingMotion` defines its own resting frame for that case.
/// The clock is **seconds since this page started animating**, not wall time.
///
/// Most of these curves loop and cannot tell the difference — a phase shift is
/// nothing to them — but anything measured from arrival can only work if zero
/// means the moment you arrived. Two things are: the mirror's sheen waits a
/// beat before its first sweep rather than greeting you mid-shine, and the
/// closing page's burst is seen from its start rather than joined part-way
/// through a habit already in flight.
struct AmbientTimeline<Content: View>: View {
    let isAnimating: Bool
    @ViewBuilder var content: (Double?) -> Content

    @State private var origin = Date()

    var body: some View {
        Group {
            if isAnimating {
                TimelineView(.animation) { timeline in
                    content(timeline.date.timeIntervalSince(origin))
                }
            } else {
                content(nil)
            }
        }
        // Swiping back to a page replays it from the top, which is what the
        // landing wants: the second viewing should still show the mirror
        // arriving rather than already sitting there.
        .onChange(of: isAnimating) { _, nowAnimating in
            if nowAnimating { origin = Date() }
        }
    }
}

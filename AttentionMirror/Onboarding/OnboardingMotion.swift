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
    static func micRipple(_ elapsed: Double?) -> (scale: CGFloat, opacity: Double,
                                                  lineWidth: CGFloat) {
        ripple(elapsed, duration: 2.6, peak: 0.48, spread: 0.58, weight: 2.2)
    }

    // A `twinkle` curve lived here for the gold sparks on the reflect page.
    // Both are gone (0072, Ananta): three dots with no relationship to the
    // drawing read as noise however gently they breathed, and the fault was
    // the dots rather than the curve. Nothing else twinkles, so the curve went
    // with them rather than waiting around for a caller.

    // MARK: The slide-four burst
    //
    // Three animations sharing one 6.6s cycle and one per-pill delay. The
    // whole effect depends on them agreeing about a single instant: `drift`
    // finishes at 77%, `zap` puffs at 77.2%, `poof` fires at 77.2%. That is
    // what makes the pill look like it burst *on contact* with the circle
    // rather than near it.

    /// The cycle every part of the burst shares. Quickened from 6.6 (Ananta,
    /// 2026-08-14) — at that pace a habit spent nearly two seconds simply
    /// sitting there before it burst.
    static let burstCycle: Double = 5.4
    /// Delays, one per pill: evenly around the cycle, so a burst every 1.8s
    /// and never two at once. They must stay at a third of the cycle each.
    static let burstDelays: [Double] = [0, 1.8, 3.6]
    /// The instant of contact.
    static let contact: Double = 0.772

    /// Everything one habit pill needs to draw itself, for one frame.
    struct HabitFrame {
        var drift: CGFloat
        var pillScale: CGFloat
        var pillOpacity: Double
        var particleTravel: CGFloat
        var particleScale: CGFloat
        var particleOpacity: Double
    }

    /// One pill's frame, or its resting state when the page is still.
    ///
    /// The resting state is **not** a phase, and that is worth stating because
    /// the obvious implementation is to pick one and it does not work: there
    /// is no instant in this cycle where a pill is both arrived and calm. It
    /// bursts the moment it arrives — that is the whole effect — so between
    /// 52% and 76% the pill is whole but still out in flight, and by the time
    /// it has landed it is already puffing. Still is assembled from the ends
    /// of different curves instead: landed, whole, nothing bursting.
    static func habitFrame(_ elapsed: Double?, delay: Double) -> HabitFrame {
        guard let elapsed else {
            return HabitFrame(drift: 0, pillScale: 1, pillOpacity: 1,
                              particleTravel: 0, particleScale: 0.4, particleOpacity: 0)
        }
        let p = phase(elapsed, duration: burstCycle, delay: delay)
        let pill = zap(p)
        let burst = poof(p)
        return HabitFrame(drift: drift(p),
                          pillScale: pill.scale, pillOpacity: pill.opacity,
                          particleTravel: burst.travel,
                          particleScale: burst.scale, particleOpacity: burst.opacity)
    }

    /// The pill: hidden, fades in, holds, then puffs up and vanishes.
    static func zap(_ p: Double) -> (scale: CGFloat, opacity: Double) {
        let opacity = stops(p, [(0, 0), (0.47, 0), (0.52, 1), (0.76, 1),
                                (0.772, 1), (0.785, 0), (1, 0)])
        let scale = stops(p, [(0, 0.92), (0.47, 0.92), (0.52, 1), (0.76, 1),
                              (0.772, 1.1), (0.785, 1.18), (1, 1.18)])
        return (CGFloat(scale), opacity)
    }

    /// One burst particle. `travel` is the fraction of its `(dx, dy)` covered.
    static func poof(_ p: Double) -> (travel: CGFloat, scale: CGFloat, opacity: Double) {
        let travel = stops(p, [(0, 0), (0.772, 0), (0.79, 0.5), (0.84, 1), (1, 1)])
        let scale = stops(p, [(0, 0.4), (0.772, 0.4), (0.79, 1), (0.84, 0.5), (1, 0.5)])
        let opacity = stops(p, [(0, 0), (0.772, 0), (0.79, 1), (0.84, 0), (1, 0)])
        return (CGFloat(travel), CGFloat(scale), opacity)
    }

    /// The wrapper drifting in toward the circle. 1 = out at its start offset,
    /// 0 = arrived. Reaches 0 at 77%, one frame before the pill bursts.
    static func drift(_ p: Double) -> CGFloat {
        CGFloat(stops(p, [(0, 1), (0.5, 1), (0.77, 0), (1, 0)]))
    }

    // MARK: The mirror landing on a tile
    //
    // One idea, in order: the grid is ordinary, a pane of glass is set down on
    // the chosen app, and then light sweeps across it to prove it is glass.
    // The app underneath keeps its colour throughout — this is something added
    // on top, never the app dimming or being disabled.

    /// Ordinary grid before anything happens. The "before" is the point: you
    /// cannot see something being added unless you saw it absent.
    static let mirrorRest: Double = 0.7
    /// How long the pane takes to settle.
    static let mirrorLand: Double = 0.7
    /// When the first sheen begins — a beat after the pane has seated, never
    /// during. See `mirrorOn`.
    static let sheenFirst: Double = 1.7
    /// One sweep, edge to edge.
    static let sheenSweep: Double = 1.2
    /// And how often it comes back.
    static let sheenPeriod: Double = 4.5

    struct MirrorOnFrame {
        var opacity: Double
        var scale: CGFloat
        /// The sheen's position across the pane, 0 to 1. `nil` when no sweep
        /// is running, which is most of the time.
        var sheen: CGFloat?
    }

    /// The pane's frame at `elapsed` seconds after the page came on screen.
    ///
    /// Plays **once** and stays, rather than looping the whole thing. The
    /// reference is a 5s loop that fades the pane out and lands it again, and
    /// that is right for a mockup you watch on repeat; on a page someone may
    /// sit on, a mirror that keeps vanishing reads as a glitch. The landing is
    /// the story and it happens on arrival; the sheen is the reminder and it
    /// comes back every few seconds.
    ///
    /// Still — Reduce Motion, or an off-screen page — is the **seated** pane
    /// with no sweep. Not the pane absent: the tile having a mirror on it is
    /// the fact the page is teaching, and that has to survive the motion being
    /// switched off.
    static func mirrorOn(_ elapsed: Double?) -> MirrorOnFrame {
        guard let elapsed else { return MirrorOnFrame(opacity: 1, scale: 1, sheen: nil) }

        let opacity: Double
        let scale: CGFloat
        if elapsed < mirrorRest {
            opacity = 0
            scale = 1.3
        } else if elapsed < mirrorRest + mirrorLand {
            let q = easeOut((elapsed - mirrorRest) / mirrorLand)
            // Fades in faster than it settles, so it is glass arriving rather
            // than a shape growing solid.
            opacity = min(q * 1.6, 1)
            // Past 100% and back: the small undershoot is what makes it read
            // as set down rather than snapped to.
            scale = CGFloat(stops(q, [(0, 1.30), (0.85, 0.985), (1, 1.0)]))
        } else {
            opacity = 1
            scale = 1
        }

        // Strictly after the landing: `sheenFirst` is past `mirrorRest +
        // mirrorLand`, and `OnboardingFlowTests` holds it there. A sweep over
        // a pane still in flight would read as a rendering artefact.
        var sheen: CGFloat?
        if elapsed >= sheenFirst {
            let local = (elapsed - sheenFirst).truncatingRemainder(dividingBy: sheenPeriod)
            if local < sheenSweep { sheen = CGFloat(smoothstep(local / sheenSweep)) }
        }
        return MirrorOnFrame(opacity: opacity, scale: scale, sheen: sheen)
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
/// Looping curves cannot tell the difference — a phase shift is nothing to
/// them — but a once-through beat like `mirrorOn` can only exist if zero means
/// "the moment you arrived". It also means the burst on the closing page is
/// seen from its start rather than joined mid-cycle.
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

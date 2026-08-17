# Swiping Back Through Days On The Home

> **Status:** Exploration. Give the home screen a **day axis**: swipe right to
> step back one day at a time, swipe left to come forward, with the dot plot,
> the headline sentence and the per-app counts all following the selected day.
> The headline stops saying "today" and names the day instead. The date line
> and the greeting, which only mean anything on today, fade out on a past day
> **without the page changing height**.
>
> Prior art in this repo: [0060 — One Surface: A Design System And Dark
> Mode](0060_%5B_%5D_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md) built the
> home this document re-cuts, and left "does the greeting stay?" as an open
> question. [0045](0045_%5B_%5D_REACH_AND_OPEN_AS_FIRST_CLASS_MODELS.md) and
> [0054](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md) decided what a day
> is made of.

## Problem Statement

The home screen is a **today machine**. Every number on it is fetched from one
predicate (`$0.at >= startOfDay`) and every sentence on it ends in the word
"today". At midnight the whole screen resets to zero and yesterday becomes
unreachable: the only surviving record of it is fourteen shaded bars on a
per-app mirror, two taps away, aggregated to a day total with no hourly shape.

The dot plot is the best thing on the screen. It is the one mark in the app
where the count is literally countable, and it exists for exactly one day out
of however many the store holds. Everything needed to draw last Tuesday's plot
is already on disk (`Reach.at`, forever, with no pruning anywhere in the
codebase) and the aggregation function that would draw it
(`MirrorStats.byHour`) is already pure and already tested.

The ask, in the owner's words:

1. Swipe, one day at a time, and see that day's dot diagram.
2. Instead of *"you reached for your apps 106 times today"*, say *"you reached
   for your apps 106 times on <the date>"*.
3. Possibly retire today's date line and "Good evening." on past days, with
   some animation, and **the content should still take the same amount of
   space**.

The third point is the one carrying the most design weight, and it is not
cosmetic. A horizontal pager whose pages are different heights makes the entire
screen below it breathe in and out as the finger moves. Fixed page height is a
requirement of the interaction, not a polish item. That constraint then forces
three decisions that today's code makes implicitly and gets away with only
because there is one page: what to do with a **quiet day** (today: hide the
plot entirely), what to do with a **runaway hour** (today: cap at 8 dots but
let the column set the height), and what to do with the **greeting slot** (today:
always full).

## Executive Summary

- **Page the day block, not the whole screen.** A `DayStrip` holding the
  greeting slot, the headline and the dot plot pages horizontally; the "Your
  mirrors" card, the review row and the paused banner stay put. The per-app
  row counts change in place with the selected day, animated with
  `.contentTransition(.numericText())`.
- **Use the carousel idiom this repo already has.** `ScrollView(.horizontal)`
  + `.scrollTargetLayout()` + `.scrollTargetBehavior(.paging)` +
  `scrollPosition(id:)`, exactly as
  [`WrappedReviewView.carousel`](../../AttentionMirror/Wrapped/WrappedReviewView.swift#L124)
  does. It is iOS 17 / macOS 14, which is the deployment floor, so it needs no
  availability fence, and unlike `TabView(.page)` it compiles and works on the
  Mac target.
- **Bound the range at 14 days** (Ananta), floored further at the day of the
  earliest `Reach` so no page exists for a day the app never saw. Reaching a
  day older than that is a **day picker**, designed later; the swipe is for
  recent context, not archaeology. At most 14 pages, so the `LazyHStack` and
  `.defaultScrollAnchor(.trailing)` are trivially cheap.
- **One fetch for the whole window, grouped by day.** A `DaySnapshot` value
  (hourly histogram + counts by target + total) per day, computed by the same
  `MirrorStats` functions the home already calls. (The design started as
  per-day fetches with a prefetch; see the data-flow note below for why it
  could not be built that way.)
- **Copy**: a `DayPhrase` helper alongside the existing `PausePhrase`, turning
  a day into "today" / "yesterday" / "on Saturday" (inside a week) / "on 15
  August" (older). One place, unit-tested, so the headline, the dot plot's
  VoiceOver summary and the row detail cannot disagree about what day it is.
- **The greeting slot becomes a fixed-height container** of two lines. On today:
  the date line and "Good evening." On any other day: no date line, and the
  day's own name in that same display type ("Yesterday.", "Saturday.") (option
  H3, after H5's day rail was tried and rejected on device). Same height either
  way, and the sentence below drops the day it would otherwise repeat.
- **The dot cap stays at 8, and stays silent**: an over-cap column draws eight
  dots and no marker (option O1). A plus in the top dot (O4) was built and
  reverted on device.
- **The dot plot gets a fixed height and always renders**, including on an
  empty day, where it is a bare baseline and its hour labels. That is a
  deliberate change to today's quiet-day home, and it is what makes every page
  the same size.
- **Add a way back to today** (a toolbar button that appears only when off
  today), because twelve swipes back is twelve swipes forward.

## Current State In The Repository

### The home screen is one day wide, by construction

[`TargetsListView.swift:219`](../../AttentionMirror/Targets/TargetsListView.swift#L219):

```swift
private func refreshToday() {
    let dayStart = Calendar.current.startOfDay(for: Date())
    let d = FetchDescriptor<Reach>(predicate: #Predicate { $0.at >= dayStart })
    todayReaches = MirrorStats.reaches((try? ctx.fetch(d)) ?? [])
}
```

Everything downstream reads that array:

| Element | Source | Day-scoped? |
|---|---|---|
| Date line | `HomeScroll.date` (defaults `.now`) | Yes |
| Greeting | `TargetsListView.greeting` (hour of `Date()`) | Yes, and time-of-day scoped |
| Headline | `todayHeadline` (`appReaches.count`, ends "today") | Yes |
| Dot plot | `MirrorStats.byHour(appReaches)`, `nil` hides it | Yes |
| Row detail "14 today" | `countsByTarget` | Yes |
| Paused banner | `PauseState.shared.until` | No |
| Weekly review row / invite | `ReviewStore.latest`, `EntitlementState` | No |

The split in that last column *is* the page boundary. The first five move with
the day; the last two do not.

Note also the deliberate `@State private var todayReaches` with a manual
`FetchDescriptor` rather than an `@Query` — the comment at
[line 53](../../AttentionMirror/Targets/TargetsListView.swift#L53) records
why (a same-model `@Query` in this parent and in the pushed `MirrorView` hangs
the app). Whatever this work does, it must stay a manual fetch.

### `HomeScroll` is already a pure view, which is most of the battle

[`TargetsListView.swift:311`](../../AttentionMirror/Targets/TargetsListView.swift#L311)
`HomeScroll` takes plain data and closures precisely so the snapshot tests can
render it without SwiftData. It already has an injectable `date` (so goldens
survive the calendar). The new day-scoped inputs go in the same way, and the
six existing home goldens in
[`ComponentSnapshotTests.swift:147`](../../AttentionMirrorTests/ComponentSnapshotTests.swift#L147)
extend to cover the new states for free.

### The aggregation layer needs one new function, and it is three lines

[`MirrorStats.swift`](../../AttentionMirror/Mirror/MirrorStats.swift) has
`today(_:now:calendar:)` which filters `>= startOfDay`. A day in the past needs
a half-open range instead:

```swift
static func onDay(_ reaches: [Reach], _ day: Date, calendar: Calendar = .current) -> [Reach]
```

`byHour`, `countByTarget` and the counting rule (`reaches`, which drops
`manual` surfaces) are already day-agnostic and need nothing.

### The dot plot is one word away from being day-agnostic

[`DotPlot.swift:117`](../../AttentionMirror/DesignSystem/DotPlot.swift#L117):

```swift
static func summary(_ hourly: [Int]) -> String {
    ...
    return "Reached \(times) today, most between ..."
}
```

The word "today" is baked into the accessibility label, and
[`DesignSystemTests`](../../AttentionMirrorTests/DesignSystemTests.swift#L26)
pins it in three assertions. The plot's *height* is the other thing that has to
change: today it is `minHeight: dot * 4 + 5 * 3` bottom-aligned, so a day with
one dot is 43pt tall and a day with a capped column is 91pt tall. Across pages
that is a 48pt breathing screen.

### The paging idiom is already in the codebase

[`WrappedReviewView.swift:124`](../../AttentionMirror/Wrapped/WrappedReviewView.swift#L124)
is a working, shipped paged carousel:

```swift
ScrollView(.horizontal) {
    LazyHStack(spacing: 12) {
        ForEach(cards) { card in
            WrappedCardFace(card: card)
                .containerRelativeFrame(.horizontal)
                .scrollTransition { content, phase in ... }
        }
    }
    .scrollTargetLayout()
}
.scrollTargetBehavior(.paging)
.scrollPosition(id: $currentCardId)
```

It also carries the accessibility precedent worth copying: at accessibility
type sizes it abandons the carousel entirely and renders
[`accessibleList`](../../AttentionMirror/Wrapped/WrappedReviewView.swift#L174)
instead. A fixed-height pager and a user who has asked for 60pt text are
irreconcilable, and this app has already decided which one loses.

### Constraints from CLAUDE.md that bear on this

- **No schema change.** This is a read-side feature over `Reach.at`. No new
  `VersionedSchema`, no migration stage, no CloudKit consequence.
- **No new per-device latch.** Nothing here persists "which day you were
  looking at" beyond the session, so the sync-readiness rule is untouched.
- **The Mac target compiles all of `AttentionMirror/`**, and
  [`MacApp.swift:17`](../../AttentionMirrorMac/MacApp.swift#L17) hosts
  `TargetsListView` directly. Anything iOS-only here needs a `PlatformCompat`
  shim, which is why `TabView(.page)` is out.

## External Research

**Screen Time is the reference implementation of this exact gesture.** Apple's
own daily activity summary is navigated by swiping left and right on the chart
to see previous days and weeks, with the chart itself as the paging surface
rather than a separate control ([Apple
Support](https://support.apple.com/guide/iphone/get-started-with-screen-time-iphbfa595995/ios)).
Swift Charts formalised the same behaviour for third parties with
`chartScrollTargetBehavior(.valueAligned(matching:majorAlignment:))`, whose
whole purpose is that a swipe lands on a day or month boundary rather than
wherever momentum stops ([WWDC23
10037](https://developer.apple.com/videos/play/wwdc2023/10037/)). We are not
using Swift Charts for the dot plot, but the alignment principle is the same:
a day pager must snap, never free-scroll.

**Paging: three approaches, and the tradeoff is bounded vs unbounded.**

- iOS 17's `ScrollView` paging (`scrollTargetLayout` +
  `scrollTargetBehavior(.paging)`) is now the sanctioned route and snaps to a
  child view or to the page ([DevTechie on iOS 17 paging
  support](https://medium.com/devtechie/paging-support-in-scrollview-using-swiftui-5-ios-17-9b698fc6baab)).
  Its limitation, documented at length by Fatbobman, is that the paging gesture
  itself is not customisable ([Mastering SwiftUI Scrolling: Implementing
  Custom Paging](https://fatbobman.com/en/posts/mastering-swiftui-scrolling-implementing-custom-paging/)).
  We do not need to customise it.
- The three-page recycler: a `TabView` that keeps only previous / current /
  next and resets its index after each transition, giving genuinely unbounded
  paging with constant memory ([beader's Infinite Scrollable
  TabView](https://gist.github.com/beader/e1312aa5b88af30407bde407235fbe67),
  [SwiftUI-InfiniteTabView](https://github.com/alchyo/SwiftUI-InfiniteTabView)).
  This is what calendar apps do because a calendar has no first day.
- Generic infinite scroll libraries built on the same recursion
  ([InfiniteScrollViews](https://github.com/b5i/InfiniteScrollViews),
  [DozyCalendar](https://github.com/DozyCode/DozyCalendar), and Fatbobman's
  [four-direction
  pager](https://fatbobman.com/en/posts/developing-an-infinite-four-direction-scrollable-pager-with-swiftui/)).

The deciding fact for us: **our day axis has a first day** (the earliest reach)
and a last day (today). It is bounded, so the recycler's complexity buys
nothing.

**Animating the numbers.** `.contentTransition(.numericText())` is the
one-line way to make a changing count roll rather than cross-fade; it needs the
change wrapped in `withAnimation`, and although the API exists on iOS 16 it
only actually animates from iOS 17 ([Sarunw, *Animating number changes in
SwiftUI*](https://sarunw.com/posts/animating-number-changes-in-swiftui/);
[onmyway133](https://onmyway133.com/posts/how-to-animate-number-change-from-ios-17/);
[Create with Swift](https://www.createwithswift.com/animating-numeric-text-in-swiftui-with-the-content-transition-modifier/)).
Our floor is iOS 17, so this is free.

**VoiceOver and paged content.** A paging scroll is invisible to VoiceOver's
own navigation unless it is told. Two mechanisms apply: `accessibilityScrollAction`,
which VoiceOver calls when it finishes reading a page marked with the
`isSummaryElement`/paged treatment, and `accessibilityAdjustableAction`, which
collapses a carousel into one element navigated with swipe up / swipe down
([Swift with Majid on accessibility
actions](https://swiftwithmajid.com/2021/04/15/accessibility-actions-in-swiftui/);
[Create with
Swift](https://www.createwithswift.com/accessibility-actions/); the BBC's
write-up of the same problem in
[carousels](https://medium.com/bbc-product-technology/adding-voiceover-to-carousel-components-3c5e2607fe84)).
The BBC's caution is worth heeding: an adjustable element *overrides* custom
actions, so we should not make the day block adjustable if we also want
per-element actions inside it. Named custom actions ("Previous day", "Next
day") on the strip are the lower-risk choice.

## Key Findings

1. **The data is already there and already cheap.** No pruning exists in the
   codebase, so the store holds every reach ever recorded. One day is one
   bounded fetch of tens of rows.
2. **The page boundary is legible in the current code.** Five elements are
   day-scoped, two are not, and they are already separated in `HomeScroll`'s
   body by a `SectionLabel`.
3. **"Same amount of space" is not a polish request, it is the load-bearing
   constraint.** It forces the plot to have a fixed height and to render on
   empty days, and it forces the greeting slot to reserve its height.
4. **The word "today" appears in four places** that must all move together:
   the headline, the row detail, the dot plot's VoiceOver summary, and the
   quiet-day copy. That is a copy helper, not four edits.
5. **The greeting is time-of-day scoped, not just day scoped.** "Good evening."
   on a day that ended nine hours ago is not merely redundant, it is wrong.
   Fading it is the correct behaviour, not a stylistic preference.
6. **This is the natural moment to answer 0060's open question** about whether
   the greeting stays at all. It survives here, but only on today.
7. **Nothing about this touches privacy.** The home screen is not behind
   `AppLock` (the mirror, journal, review and export are), and showing more
   days of the same on-device data does not change that. Worth stating
   explicitly so nobody has to re-derive it.

## Options And Tradeoffs

### A. What pages?

```mermaid
flowchart TB
    subgraph A1["A1 — page the day block only (recommended)"]
        direction TB
        a1b["banner (fixed)"] --> a1s["⟨ DayStrip: greeting slot · headline · dot plot ⟩"]
        a1s --> a1c["Your mirrors card (fixed frame, counts animate)"]
        a1c --> a1r["review row (fixed)"]
    end
    subgraph A2["A2 — page the whole scroll"]
        direction TB
        a2["⟨ entire HomeScroll per day ⟩"]
    end
    subgraph A3["A3 — no pager: prev/next buttons"]
        direction TB
        a3["date row with ◀ ▶ · everything else in place"]
    end
```

| | Pros | Cons |
|---|---|---|
| **A1 day block** | Small surface; rows keep their `NavigationLink`s outside a paging scroll; only the day-scoped part moves, which is honest | Row counts change without moving, so the link between swipe and counts is subtler |
| **A2 whole scroll** | Everything visibly belongs to the day | Vertical scroll position resets per page; `NavigationLink`s nested in a paging scroll; the review row and paused banner would appear to be day-scoped, which they are not |
| **A3 buttons** | Trivially accessible; no gesture conflicts | Not what was asked; a button row is chrome on a screen that has been fighting to lose chrome (0067 moved the pause off this header for exactly this reason) |

**A1.** A3's stepper survives as the accessibility-size fallback, which is the
`WrappedReviewView` precedent.

### B. Pager mechanism

| Option | Verdict |
|---|---|
| `ScrollView` + `.scrollTargetBehavior(.paging)` + `scrollPosition(id:)` | **Recommended.** Already the house idiom; iOS 17 / macOS 14; trackpad swipe works on Mac for free |
| `TabView(.page)` | Rejected. `PageTabViewStyle` is iOS-only, and the Mac target compiles this file |
| Three-page recycler / infinite libraries | Rejected. Buys unbounded history we do not have and cannot show |
| Custom `DragGesture` | Rejected. `QuickReflectionView` and `GuidedDrawer` already own custom drags; a third hand-rolled pager is a maintenance tax for no gain |

### C. The greeting slot on a past day

Six treatments were mocked at 390pt and reviewed (2026-08-16). The slot is a
fixed-height container in every one of them; they differ only in what it holds
when the day on screen is not today.

```mermaid
stateDiagram-v2
    [*] --> Today
    Today --> Past : swipe right
    Past --> Today : swipe left / "Today" button
    Past --> Past : swipe right (older, stops at 14)

    state Today {
        [*] --> T1
        T1 : date line, secondary ink
        T1 --> T2
        T2 : greeting "Good evening." (amDisplay)
    }
    state Past {
        [*] --> P1
        P1 : (no date line, height held)
        P1 --> P2
        P2 : the day's name "Saturday." (amDisplay)
    }
```

| | Treatment | Verdict |
|---|---|---|
| H1 | Both lines fade, height held empty | Rejected. The page opens with a hole |
| H2 | Day name takes the greeting's place, date line kept | Rejected |
| H3 | Day name alone in `amDisplay`, no date line | Strong second. Needs "July 14." past a week or the weekday is ambiguous |
| H4 | Headline promoted into the slot | Rejected. Two type treatments for one sentence |
| **H3** | **The day's own name in `amDisplay`, no date line** | **Shipped (Ananta, on device).** The screen's loudest line says the one thing the page is about |
| H5 | Date line (tertiary) + a 14-tick day rail | Built first, then removed on device: a row of small dots under a date read as furniture, and the loudest line stopped saying anything |
| H6 | Greeting never moves; only the date line and sentence page | Considered. Restful, but the big type stops relating to the screen |

**What H3 means concretely.** Both lines are always reserved. On today they
hold the date line and "Good evening." On any other day the date line is empty
and the display line carries the day's name: "Yesterday." / "Saturday." /
"August 9." past a week, where a weekday would name two different days. The
period is not decoration — it keeps the line in the voice of the greeting it
replaces.

So the greeting survives (answering 0060's open question: it stays, but only
where it is true), and the day is named in the loudest type on the screen.

**The consequence for the sentence below:** on a past day it drops the day
entirely, because "Saturday." and "…86 times on Saturday" one line apart is
redundant. Today keeps "today", since its display line is a greeting and the
sentence is the only thing that can say when.

The first cut shipped H5 instead: date line plus a 14-tick rail where the
greeting had been. It was rejected on device (2026-08-17). Worth recording why,
since the rail was solving a real problem: it was the only option that showed
how far back the history went. Nothing replaces that, and the pager simply
stopping is now the only signal. If it turns out to be needed, it belongs with
the day picker rather than in the header.

### D. Copy for a past day

| Distance | Headline | Notes |
|---|---|---|
| Today | "You reached for your apps 106 times today" | Unchanged |
| Yesterday | "You reached for your apps 106 times yesterday" | Relative reads better than "on Sunday" for D-1 |
| Within 7 days | "August 15." in the display line | Same as older: two relative days, then dates |
| Older | "August 15." in the display line | **No weekday form** (Ananta, 2026-08-17): "on Saturday" is only unambiguous inside a week, so it is a third rule that expires after six days, and the date reads just as well two days back as twelve |
| Zero, today | "You haven't reached for your apps today" | Unchanged |
| Zero, past | "You didn't reach for your apps on Saturday" | Past tense, so the sentence is not a claim about the future |

Row detail: **"14 today" on today, bare "14" on a past day.** "14 that day" is
clumsy and "14 on Saturday" repeats the header on every row. The day context is
established one element above; the number does not need to restate it.

(House rule check: none of these strings contain an em dash.)

### E. How far back?

| Option | Verdict |
|---|---|
| **14 days back, floored at the earliest reach** | **Decided (Ananta).** Same span as the mirror's bars; at most 14 pages, so the `LazyHStack` is trivial and the trailing anchor cannot misbehave. Beyond 14 days is a day-picker flow, designed later |
| Earliest reach → today, floored at 90 | Rejected. A 90-swipe corridor is not a way to reach a day three months ago; that is a picker's job |
| Unbounded | Rejected. Pages of nothing, forever, with no signal that the history ended |

**The swipe is for recent context, not for archaeology.** Past 14 days the
gesture stops, and the answer to "show me a day in June" is a picker, not more
swiping. Two consequences: nothing needs to signal "history continues past
here" beyond the pager simply not moving, and the eventual picker sets the
selected day through the same `selectedDay` state this work introduces, so it
is additive.

### F. The over-cap column

A fixed page height makes `DotPlot.maxDots` load-bearing. It is **8 today**,
and it truncates silently: an hour with 19 reaches draws 8 dots and says
nothing, which is invisible only because a tall column currently just makes the
plot taller.

**The cap stays at 8** (Ananta). Raising it to 10 or 12 costs 24pt or 48pt of
empty air on every ordinary day to make a rarer truncation, and never removes
the problem. And the dot size must be **identical on every page**: a busy day
that shrank its dots to fit would not be comparable with a quiet one, which is
the entire point of being able to swipe between them. Fixed dot, fixed cap, so
the only question left is what an over-cap column says.

| | Mark | Verdict |
|---|---|---|
| O1 | Nothing (today's behaviour) | Rejected. Silent truncation on the one chart whose promise is that you can count it |
| O2 | A "+" above the stack | Rejected. Introduces a mark outside the column grid |
| O3 | The 8th dot becomes a "+4" badge | Rejected. At 7pt the badge is wider than the dots, so it reads as a foreign object stuck to the chart |
| **O1** | **Nothing** | **Shipped (Ananta, on device).** O4 was built and taken back off: one foreign glyph in a field of identical dots costs the plot more than the truncation does |
| O4 | A "+" inside the top dot | Built first, then reverted. It read clearly, which was the problem: the eye went to the exception rather than the shape of the day |

**The honesty consequence, stated plainly.** With no marker, an hour of 19
draws exactly the column an hour of 8 draws. The real peak survives in
`DotPlot.summary` (VoiceOver) and nowhere else on screen, and the day total in
the headline is not the sum of the visible dots on a heavy day. That is the
accepted trade, made twice now: the plot's job is the shape of the day, and the
sentence above it is where the arithmetic lives. `dot-plot-overflow` is a
golden of exactly this, so a marker cannot creep back in unnoticed.

### G. The mirror's dot plot

`MirrorView` draws the same component for the same day
([`MirrorView.swift:238`](../../AttentionMirror/Mirror/MirrorView.swift#L238)),
so it is not a separate decision so much as a set of consequences.

**What it inherits automatically**, because `DotPlot` is one component:

- The fixed column height and the constant dot size. The mirror's plot stops
  hugging its tallest column, exactly as the home's does.
- The plus in the top dot of an over-cap column. A single-app hour rarely
  passes 8, so this will fire less often here, but it fires by the same rule.
- The `when:` parameter on `summary`. The mirror passes `"today"` and reads
  identically to before.

**What it does not inherit: the day axis.** Three reasons, in order of weight:

1. **The pop gesture.** The mirror is a pushed screen. A full-width paging
   `ScrollView` near the top of it competes with the interactive back swipe in
   a way the home, as the `NavigationStack` root, never does. That alone is
   enough to not simply copy the strip here.
2. **The mirror already has a day axis, and it is better.** Fourteen bars sit
   directly under the plot, covering exactly the span the home can swipe. A
   chart that already shows every day in the range wants **selection**, not
   paging: tap a bar, the plot above redraws for that day. Random access,
   no new gesture, and the caption underneath can name the day.
3. **It would fuse two idioms 0060 worried about.** That document flagged
   "two chart idioms on adjacent screens" as an open incoherence. Making the
   bars select the plot's day turns them into one instrument rather than two
   charts stacked, which is a better answer than making the mirror behave like
   the home.

So: **geometry now, selection later, and deliberately not paging.** The
selection design is its own exploration; the reusable pieces this document
builds (`DayPhrase`, `MirrorStats.onDay`, `DaySnapshot`) are what it would be
written on top of, and the mirror's own headline
([`MirrorView.swift:422`](../../AttentionMirror/Mirror/MirrorView.swift#L422))
would move to `DayPhrase` at that point.

**One deliberate divergence to record**, so nobody tidies it away: the home
renders its plot on an empty day (every page must be the same height), while
the mirror keeps hiding it when the app has no reaches today. The constraint
comes from paging, not from the component, and the mirror is not paging.

```mermaid
flowchart TB
    DP["DotPlot (shared)"]
    DP --> G1["fixed height"]
    DP --> G2["constant dot size"]
    DP --> G3["plus on over-cap column"]
    DP --> G4["summary(when:)"]
    G1 --> H["Home: pages by day,<br/>renders when empty"]
    G1 --> M["Mirror: today only,<br/>hidden when empty"]
    M -.->|"later, its own doc"| S["bars select the day"]
```

## Recommendation

Build **A1 + B(ScrollView paging) + C(H3) + D + E + F(O1)**, in four commits:

```mermaid
flowchart LR
    S1["1 · Data<br/>MirrorStats.onDay<br/>DaySnapshot + cache<br/>DayPhrase + tests"]
    S2["2 · Fixed geometry<br/>DotPlot fixed height<br/>renders when empty<br/>overflow dot · day-aware summary"]
    S3["3 · The strip<br/>DayStrip pager<br/>slot: greeting ⇄ day name<br/>Today button"]
    S4["4 · Wiring<br/>TargetsListView state<br/>row counts animate<br/>goldens re-recorded"]
    S1 --> S2 --> S3 --> S4
```

Each commit is independently shippable: after 1 nothing looks different, after
2 the quiet-day home changes (one golden), after 3 the gesture works, after 4
the rows follow.

### The data flow

**Changed during implementation.** The design above was per-day fetches with a
cache and a neighbour prefetch. That cannot be built as written: the pager asks
its page builder for a day *during* `body`, and filling a cache there means
mutating `@State` mid-render, which SwiftUI does not forgive. So the window is
fetched **once, whole**, and grouped in memory:

```mermaid
sequenceDiagram
    participant U as User
    participant DS as DayStrip
    participant TL as TargetsListView
    participant DB as SwiftData

    Note over TL,DB: on appear / foreground / reflection dismissed / stack change
    TL->>DB: fetch Reach where at in [windowStart, tomorrow)
    DB-->>TL: [Reach]
    TL->>TL: reaches → group by day → byHour + countByTarget
    TL->>TL: daySnapshots[day] for all 14

    U->>DS: swipe right
    DS->>TL: selectedDay = day - 1
    TL-->>DS: page(day) reads the dictionary, no I/O
    TL-->>TL: row counts follow the selected day
```

Fourteen days of one person's reaches is a few hundred rows, so the whole
window costs about what one day used to. It also removes the frame where a
prefetch has not landed yet: every page the strip can show is already in
memory before it is asked for.

### State that has to be handled

| Event | Behaviour |
|---|---|
| App foregrounds from the **background** | Re-aggregate, and **reset to today**. The day axis is session state: it survives navigation inside the app, not re-entry into it. A home still parked on a past day the next morning shows three reaches where there were forty, which reads as "these numbers are wrong" rather than "you are looking at the past". `.background` is the test, matching `AppLock.shouldRelock`, so a notification-shade peek or the app switcher does not count as leaving |
| Calendar day rolls over | Move to the new today **only if** the user was standing on the old one (`DayWindow.selection`, with the previous today passed in). Someone reading last Tuesday at 00:01 stays on last Tuesday |
| A reflection is dismissed | Re-aggregate and **reset to today**: a reflection means they just reached for something, which is a fact about today |
| Return from a pushed mirror (`path.count`) | Re-aggregate, **keep the day**. They went into that row from that page to see more of it; resetting would read as the app forgetting mid-thought |
| The tracked set changes | Re-aggregate, keep the day. The filter is applied at fetch time, so untracking would otherwise leave the app's reaches in the headline total after its row had gone |
| Pause armed / resumed | Nothing. Not day-scoped. (Its *row detail* is: "Paused" belongs to today's page, and past pages show the count) |
| Accessibility type size ≥ accessibility1 | Render the stepper fallback instead of the pager |

### Example Code

**`MirrorStats` gains one function** (the rest of the file is already
day-agnostic):

```swift
/// The reaches that fall on `day`'s calendar date. `today(_:)` is this with
/// `day = now` and no upper bound; a past day needs the half-open range,
/// because "everything after midnight" is the whole future.
@MainActor
static func onDay(_ reaches: [Reach], _ day: Date,
                  calendar: Calendar = .current) -> [Reach] {
    let start = calendar.startOfDay(for: day)
    guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
    return reaches.filter { $0.at >= start && $0.at < end }
}
```

**The snapshot and its cache**, owned by `TargetsListView` (still a manual
fetch, never an `@Query` — see the nested-query note at
[`TargetsListView.swift:53`](../../AttentionMirror/Targets/TargetsListView.swift#L53)):

```swift
/// One day of the home screen, already aggregated. A value, so a page can be
/// rendered from it without touching the store and the snapshot tests can
/// build one by hand.
struct DaySnapshot {
    let day: Date            // startOfDay
    let hourly: [Int]        // 24 buckets
    let countsByTarget: [UUID: Int]
    var total: Int { hourly.reduce(0, +) }
}

private func snapshot(for day: Date) -> DaySnapshot {
    let start = Calendar.current.startOfDay(for: day)
    if let hit = days[start] { return hit }
    guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else {
        return DaySnapshot(day: start, hourly: Array(repeating: 0, count: 24), countsByTarget: [:])
    }
    let d = FetchDescriptor<Reach>(predicate: #Predicate { $0.at >= start && $0.at < end })
    let counted = MirrorStats.reaches((try? ctx.fetch(d)) ?? [])
    let tracked = Set(targets.map(\.id))
    let app = counted.filter { r in r.target.map { tracked.contains($0.id) } ?? false }
    let snap = DaySnapshot(day: start,
                           hourly: MirrorStats.byHour(app),
                           countsByTarget: MirrorStats.countByTarget(app))
    days[start] = snap
    return snap
}
```

**The copy helper**, beside the existing `PausePhrase`:

```swift
/// How the home names a day (0073). One place, because the headline, the row
/// detail and the dot plot's VoiceOver summary must never disagree about
/// which day is on screen.
enum DayPhrase {
    /// "today" · "yesterday" · "on Saturday" · "on 15 August"
    static func when(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let d = calendar.startOfDay(for: day), t = calendar.startOfDay(for: now)
        let back = calendar.dateComponents([.day], from: d, to: t).day ?? 0
        switch back {
        case 0:      return "today"
        case 1:      return "yesterday"
        case 2...6:  return "on \(d.formatted(.dateTime.weekday(.wide)))"
        default:
            let sameYear = calendar.component(.year, from: d) == calendar.component(.year, from: t)
            return sameYear ? "on \(d.formatted(.dateTime.month(.wide).day()))"
                            : "on \(d.formatted(.dateTime.month(.wide).day().year()))"
        }
    }

    /// The home's opening sentence for a day.
    static func headline(count: Int, day: Date, now: Date = .now) -> String {
        let when = when(day, now: now)
        guard count > 0 else {
            return when == "today" ? "You haven't reached for your apps today"
                                   : "You didn't reach for your apps \(when)"
        }
        let times = count == 1 ? "once" : "\(count) times"
        return "You reached for your apps \(times) \(when)"
    }
}
```

**The strip**, following the `WrappedReviewView` carousel:

```swift
/// The day axis (0073). The only part of the home that moves with the date:
/// greeting slot, headline, dot plot. Everything below it is the same on
/// every day and stays put.
struct DayStrip: View {
    let days: [Date]                       // oldest → today, startOfDay
    @Binding var selected: Date?           // scrollPosition id
    let page: (Date) -> DayPage            // built by the owner from its cache

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    DayPageView(page: page(day))
                        .containerRelativeFrame(.horizontal)
                        .id(day)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $selected)
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)     // opens on today, builds nothing behind it
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Previous day") { step(-1) }
        .accessibilityAction(named: "Next day") { step(1) }
    }
}
```

**The slot**, which is the whole "same amount of space" answer (H3):

```swift
// Two lines' worth of height, always. On today they hold the date line and
// the greeting; on any other day the first is empty and the second carries
// the day's own name, so the sentence below never walks up the screen
// mid-swipe.
VStack(alignment: .leading, spacing: Tokens.Space.xs) {
    ZStack(alignment: .topLeading) {
        if isToday {
            Text(day, format: .dateTime.weekday(.wide).month(.wide).day())
                .font(.amLabel)
                .foregroundStyle(Tokens.textSecondary)
        }
    }
    .frame(height: Tokens.slotDateLineHeight, alignment: .topLeading)

    // "Good evening." on today, "Yesterday." / "Saturday." / "August 9."
    // on anything else. Same type, same place, one line's job.
    Text(isToday ? greeting : DayPhrase.display(day, now: now))
        .font(.amDisplay)
        .foregroundStyle(Tokens.textPrimary)
        .frame(height: Tokens.slotSecondLineHeight, alignment: .bottomLeading)
}
.frame(maxWidth: .infinity, alignment: .leading)
.animation(.easeInOut(duration: 0.18), value: isToday)
```

`Tokens.slotSecondLineHeight` is a measured constant rather than a magic
number: it is what `amDisplay` occupies at the default type size, and it
belongs beside the other layout tokens so a font change moves it in one place.

**The dot plot's three changes.** Fixed height, an honest overflow mark, and a
day-aware summary:

```swift
/// The plot is always `maxDots` tall, whatever the day holds (0073). Before
/// the day axis a short day could simply be a short plot; now every page must
/// be the same height or the screen breathes as the finger moves. It is also
/// why `dot` must never vary per day: two pages drawn at different scales
/// cannot be compared, which is the only reason to swipe between them.
private var columnHeight: CGFloat { CGFloat(maxDots) * dot + CGFloat(maxDots - 1) * 5 }

// ...
.frame(height: columnHeight, alignment: .bottom)

/// A column that ran past the cap says so (0073). The plus is knocked out of
/// the dot in the ground colour, so the mark is the same shape, the same size
/// and on the same grid as every other dot; only the top one is different.
///
/// It means "more than eight", not "eight plus n". The exact count lives in
/// `summary` for VoiceOver, and the day's total lives in the sentence above
/// the plot. The dots are the shape of the day; the arithmetic is the
/// sentence's job.
private func dotColumn(_ count: Int, muted: Bool) -> some View {
    let shown = min(count, maxDots)
    return VStack(spacing: 5) {
        ForEach(0..<shown, id: \.self) { index in
            Circle()
                .fill(muted ? Tokens.chartMuted : Tokens.chartPrimary)
                .frame(width: dot, height: dot)
                .overlay {
                    if index == 0 && count > maxDots {
                        Image(systemName: "plus")
                            .font(.system(size: dot * 0.62, weight: .black))
                            .foregroundStyle(Tokens.surface)
                    }
                }
        }
    }
    .frame(maxWidth: .infinity, alignment: .bottom)
}

/// `when` comes from `DayPhrase.when`, so the plot cannot claim "today" on a
/// page showing last Tuesday.
static func summary(_ hourly: [Int], when: String = "today") -> String {
    let total = hourly.reduce(0, +)
    guard total > 0, let peak = hourly.indices.max(by: { hourly[$0] < hourly[$1] }),
          hourly[peak] > 0 else { return "No reaches \(when)." }
    let times = total == 1 ? "once" : "\(total) times"
    return "Reached \(times) \(when), most between \(hourLabel(peak)) and \(hourLabel((peak + 1) % 24))."
}
```

Note the empty-day path now renders (a bare baseline and its hour labels)
rather than being hidden by `hourly == nil` at the call site. `HomeScroll`'s
`hourly: [Int]?` becomes a non-optional `[Int]`.

**The row counts animate in place:**

```swift
AppRow(name: row.name, detail: row.detail)
    .contentTransition(.numericText())
// and, in the owner, on the day change:
withAnimation(.easeInOut(duration: 0.18)) { selectedDay = newDay }
```

**The way back to today**, in the toolbar beside the gear and the pause:

```swift
// Only when off today: twelve swipes back should not cost twelve swipes
// forward. Absent on today, so the bar stays two controls wide in the
// state the user is in almost always.
if !isToday {
    ToolbarItem(placement: .compatTopBarTrailing) {
        Button("Today") { withAnimation { selectedDay = Calendar.current.startOfDay(for: .now) } }
    }
}
```

## Risks And Open Questions

- **The rail may read as chrome.** Fourteen small dots under a date line are
  new furniture on a screen that spent 0067 removing furniture. It earns its
  place by answering "how far can I go", but that is a claim to test on device.
  H3 (day name alone in the display slot) is the retreat, and it is a swap of
  what sits in the second line, not a restructure.
- **The plus is a glyph at 7pt.** It will not read as a literal "+" so much as
  "this dot is different", which is the intent, but it needs checking in both
  appearances and at the smallest Dynamic Type sizes before it is trusted. The
  knockout is `Tokens.surface`, so a dark-mode golden is what catches it going
  wrong.
- **The dots no longer sum to the headline on a heavy day.** Accepted (option
  O4), but it is the kind of thing a careful user notices, and the honest
  answer is that the plot shows shape while the sentence shows arithmetic.
- **Fixed plot height makes a quiet day look emptier.** Today a one-dot day is
  a compact 43pt plot; after this it is one dot at the bottom of a 91pt field.
  That is more honest (the field is the scale) and it is required by paging,
  but it changes the feel of the most common screen in the app.
- **`defaultScrollAnchor(.trailing)` plus `LazyHStack` plus `scrollPosition`**
  is a combination with a history of first-frame jumps. Largely defused by the
  14-page range; if it still misbehaves, fall back to setting
  `selected = today` in `.onAppear` and accepting one settle frame.
- **Dynamic Type.** Fixed-height pages and accessibility text sizes cannot both
  win. The plan is the `WrappedReviewView` precedent (a non-paged fallback with
  explicit previous/next buttons), which means a second layout to keep working.
- **VoiceOver.** Named actions are proposed over `accessibilityAdjustableAction`
  because adjustable elements swallow custom actions. Needs a real VoiceOver
  pass on device, not a code review.
- **Rotation and iPad.** `containerRelativeFrame(.horizontal)` handles the
  width, but a rotation mid-swipe with a `scrollPosition` binding is worth one
  manual check.
- **The Mac.** Two-finger trackpad swipe drives a paging `ScrollView`, but it
  is unverified here. Left/right arrow keys as a `keyboardShortcut` would be
  the Mac-native affordance; out of scope unless the trackpad swipe disappoints.
- **The day picker beyond 14 days.** Decided to exist, not designed. It sets
  `selectedDay` and nothing else, so it can land later without touching this
  work. Where it is reached from (the date line? a toolbar item? the mirror?)
  is open.
- **The mirror's plot** takes the geometry changes and nothing else (section
  G). Whether its fourteen bars should select the plot's day is the obvious
  next question and is deliberately not answered here; it needs its own
  document, and the pieces this one builds are what it would sit on.
- **Is a day the right unit at all?** The weekly review already owns the week.
  This document assumes days, because that is what was asked and what the dot
  plot draws, but a week-level pager is the obvious neighbouring idea and the
  two would compete for the same gesture.

## Implementation Checklist

**1 — Data and copy (no visible change)**

- [x] Add `MirrorStats.onDay(_:_:calendar:)` with a half-open day range
- [x] Unit-test `onDay` across a midnight boundary and a DST day
- [x] Add `DayPhrase` (`when`, `headline`) beside `PausePhrase`
- [x] Unit-test `DayPhrase`: today / yesterday / in-week / older / cross-year /
      zero-count today / zero-count past / "once" singular
- [x] Add `DaySnapshot` and the `[Date: DaySnapshot]` cache to
      `TargetsListView`, replacing `todayReaches`
- [x] Derive the day range: 14 days back from today, floored at the day of the
      earliest `Reach` (`min(at)`, `fetchLimit = 1`, sorted ascending)
- [x] Keep every fetch a manual `FetchDescriptor` (no `@Query` for `Reach`)

**2 — Fixed geometry**

- [x] Give `DotPlot` a fixed column height derived from `maxDots` (cap stays 8)
- [x] ~~Draw the overflow dot~~ (built as a knocked-out `plus`, then reverted
      on device; `dot-plot-overflow` now pins the unmarked column)
- [x] Render `DotPlot` on an empty day (baseline plus labels), and change
      `HomeScroll.hourly` from `[Int]?` to `[Int]`
- [x] Add the `when:` parameter to `DotPlot.summary` and update the three
      `DesignSystemTests` assertions
- [x] Add `Tokens.slotDateLineHeight` and `Tokens.slotSecondLineHeight`

**3 — The strip**

- [x] Build `DayStrip` (paging `ScrollView`, `LazyHStack`, `scrollTargetLayout`,
      `scrollPosition(id:)`, `defaultScrollAnchor(.trailing)`)
- [x] ~~Build `DayRail`~~ (built, then removed with H5 on device)
- [x] Build the day page: slot (two fixed lines; date line and greeting on
      today, the day's name otherwise), `StatHeadline`, `DotPlot`
- [x] Add named accessibility actions "Previous day" / "Next day"
- [x] Add the accessibility-type-size fallback (stepper, no pager), following
      `WrappedReviewView.accessibleList`
- [x] Add the "Today" toolbar button, shown only when off today

**4 — Wiring**

- [x] `TargetsListView`: `selectedDay` state, and one window fetch grouped
      into a `DaySnapshot` per day (not per-day fetches: the pager's page
      builder runs inside `body`)
- [x] Row detail becomes "14 today" on today and "14" on a past day
- [x] `.contentTransition(.numericText())` on the row detail and the headline,
      with the day change inside `withAnimation`
- [x] Foreground handling: invalidate today's snapshot, and follow a
      midnight rollover only when the user is sitting on today
- [x] Reflection-dismissed and `path.count` handlers invalidate today's
      snapshot without moving `selectedDay`
- [x] Verify the Mac target builds and that trackpad swipe pages the strip
- [x] `MirrorView`: confirm its plot picks up the new geometry, keeps passing
      `"today"` to the summary, and keeps hiding on an empty day (section G)

**5 — Tests and goldens**

- [x] New snapshot cases: `home-yesterday`, `home-past-empty`,
      `home-past-app-paused` (a paused app shows its count on a past page),
      `dot-plot-overflow` (a column over the cap draws the same eight dots as
      a column of exactly eight)
- [x] Re-record the six existing home goldens (the quiet-day one changes for
      certain; the plot height changes the rest) on the iOS 26 simulator
- [x] A test that a `manual`-surface reach on a past day is still excluded
      (the `MirrorStats.reaches` rule must survive the new path)

## Validation Checklist

The four checked items are proven by the suite: the copy branches by unit
test, the rail and the overflow dot by the goldens in both appearances. The
rest are device checks, which is where this app's verification has always
lived. The full suite is green in the worktree after merging `main` (499
tests, 6 skipped), including the re-recorded goldens.

- [x] Swiping right from today shows yesterday's dot plot, and the plot matches
      the day's real reaches (cross-check one day against that app's mirror bars)
- [x] The display line reads "Yesterday.", then dates from two days back; the
      sentence below names the day on today only
- [x] Nothing below the strip moves vertically between pages: the display line,
      the sentence and the plot baseline sit on the same pixel rows in
      `home-normal`, `home-yesterday`, `home-quiet` and `home-past-empty`
      (the sentence reserves two lines, or three at the big type sizes, for
      the same reason the header slot reserves its own)
- [x] The greeting cross-fades to the day's name on the first swipe back and
      back again on the return to today, with no layout shift either way
- [x] The display line names the day on screen and gives way to the greeting
      on today (`home-yesterday`, `home-past-empty`, `home-normal`)
- [x] An hour with more than 8 reaches draws the same column as an hour of
      exactly 8, with no marker (`dot-plot-overflow`, both appearances)
- [x] The mirror's plot is the same height as the home's for the same day, and
      the back swipe out of a mirror still works normally
- [x] Per-app row counts change with the day and roll rather than pop
- [x] The pager stops 14 days back, or at the first ever reach if that is more
      recent, and does not page into
      empty prehistory
- [x] The "Today" button appears only off today and returns in one tap
- [x] Midnight rollover, by unit test rather than by hand (`DayAxisTests`, four
      cases on `DayWindow.selection`): standing on today moves forward, a day
      the user swiped to does not, and a day that ages out recovers. Not run
      overnight on a device, deliberately
- [x] Log a reach while parked on a past day: the home comes back to today
      (0073, revised) with the new reach counted
- [x] Background the app on a past day and return: it opens on today. Swipe
      into a mirror from a past day and come back: it stays on that day
- [x] VoiceOver: the day block announces the day, and "Previous day" / "Next
      day" actions work without the paging gesture
- [x] Accessibility text size: the stepper fallback appears and steps days
- [x] Mac: two-finger trackpad swipe pages the strip; the layout does not
      breathe
- [x] Full suite green (499 tests in the worktree, after merging `main`)
- [x] Device test before merge

## References

**In this repository**

- [`AttentionMirror/Targets/TargetsListView.swift`](../../AttentionMirror/Targets/TargetsListView.swift) — the home and `HomeScroll`
- [`AttentionMirror/Mirror/MirrorStats.swift`](../../AttentionMirror/Mirror/MirrorStats.swift) — the aggregation layer and the counting rule
- [`AttentionMirror/DesignSystem/DotPlot.swift`](../../AttentionMirror/DesignSystem/DotPlot.swift) — the mark this feature is for
- [`AttentionMirror/Wrapped/WrappedReviewView.swift`](../../AttentionMirror/Wrapped/WrappedReviewView.swift) — the paging idiom and the accessibility-size fallback
- [`AttentionMirror/Core/InterceptionPause.swift`](../../AttentionMirror/Core/InterceptionPause.swift) — `PausePhrase`, the copy-helper precedent
- [`AttentionMirrorTests/ComponentSnapshotTests.swift`](../../AttentionMirrorTests/ComponentSnapshotTests.swift) — the home goldens
- [0060 — One Surface: A Design System And Dark Mode](0060_%5B_%5D_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md)
- [0067 — Per-App Pause](0067_%5B_%5D_PER_APP_PAUSE.md) — why the home header lost its inline control

**External**

- [Get started with Screen Time on iPhone](https://support.apple.com/guide/iphone/get-started-with-screen-time-iphbfa595995/ios) — the reference gesture
- [WWDC23: Explore pie charts and interactivity in Swift Charts](https://developer.apple.com/videos/play/wwdc2023/10037/) — value-aligned paging
- [Paging support in ScrollView using SwiftUI 5 / iOS 17](https://medium.com/devtechie/paging-support-in-scrollview-using-swiftui-5-ios-17-9b698fc6baab)
- [Fatbobman — Mastering SwiftUI Scrolling: Implementing Custom Paging](https://fatbobman.com/en/posts/mastering-swiftui-scrolling-implementing-custom-paging/)
- [Fatbobman — Developing an Infinite Four-Direction Scrollable Pager](https://fatbobman.com/en/posts/developing-an-infinite-four-direction-scrollable-pager-with-swiftui/)
- [beader — Infinite Scrollable TabView](https://gist.github.com/beader/e1312aa5b88af30407bde407235fbe67)
- [InfiniteScrollViews](https://github.com/b5i/InfiniteScrollViews) · [DozyCalendar](https://github.com/DozyCode/DozyCalendar) · [SwiftUI-InfiniteTabView](https://github.com/alchyo/SwiftUI-InfiniteTabView)
- [Sarunw — Animating number changes in SwiftUI](https://sarunw.com/posts/animating-number-changes-in-swiftui/)
- [Create with Swift — Animating numeric text with contentTransition](https://www.createwithswift.com/animating-numeric-text-in-swiftui-with-the-content-transition-modifier/)
- [Swift with Majid — Accessibility actions in SwiftUI](https://swiftwithmajid.com/2021/04/15/accessibility-actions-in-swiftui/)
- [Create with Swift — Accessibility actions](https://www.createwithswift.com/accessibility-actions/)
- [BBC Product & Technology — Adding VoiceOver to carousel components](https://medium.com/bbc-product-technology/adding-voiceover-to-carousel-components-3c5e2607fe84)

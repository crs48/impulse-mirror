import SwiftUI

/// One page of the day strip: the sentence and the shape of a single day
/// (0073). A value, so the pager can be rendered from fixtures and the owner
/// stays the only thing that touches the store.
struct DayPage {
    let headline: String
    /// 24 buckets, index == hour. Never nil: an empty day is a plot with
    /// nothing in it, because every page has to be the same height.
    let hourly: [Int]

    static let blank = DayPage(headline: "", hourly: Array(repeating: 0, count: 24))
}

/// The home's day axis (0073). The only part of the screen that moves with the
/// date: the header slot, the headline and the dot plot. The mirrors card, the
/// weekly review row and the paused banner are the same on every day and stay
/// outside it.
///
/// Idiom is `WrappedReviewView.carousel`'s: a paging `ScrollView` rather than
/// `TabView(.page)`, which is iOS-only and would not compile in the Mac target
/// that builds this file. The window is at most fourteen days (`DayWindow`), so
/// the `LazyHStack` never has to be clever and `.defaultScrollAnchor(.trailing)`
/// opens on today without building the pages behind it.
struct DayStrip: View {
    /// Oldest first, today last: the pager's natural left-to-right order, so
    /// swiping right walks backwards in time the way a calendar does.
    let days: [Date]
    var selected: Binding<Date?>
    /// "Now", injectable so the goldens do not change with the calendar.
    let now: Date
    /// Shown on today only. It is about the hour you are in, not about the day
    /// on screen, which is exactly why it does not follow you into the past.
    let greeting: String
    let page: (Date) -> DayPage
    /// False renders the selected day alone, with no scroll around it. The
    /// snapshot tests set it for the same reason `HomeScroll` exposes
    /// `content`: `ImageRenderer` ignores scroll position, so a golden of the
    /// pager is a golden of two half-pages side by side.
    var scrolls = true
    /// 0094 — opens the day in the Overview, where an hour past the plot's
    /// eight dots can be read in full. Nil leaves the plot a picture.
    var onOpenDay: ((Date) -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.calendar) private var calendar

    /// The two header lines' reserved heights, **scaled with their own text
    /// styles**. Plain point constants clamped the lines at the default size
    /// and then let the text overflow: `frame(height:)` does not clip, so at a
    /// notch or two of Larger Text the display line grew upward out of its
    /// 41pt and collided with the date line above it. Same pattern as
    /// `GuidedDrawer.drawerHeight`.
    @ScaledMetric(relativeTo: .subheadline)
    private var dateLineHeight: CGFloat = Tokens.slotDateLineHeight
    @ScaledMetric(relativeTo: .largeTitle)
    private var secondLineHeight: CGFloat = Tokens.slotSecondLineHeight

    var body: some View {
        if !scrolls {
            dayPage(selectedDay)
        } else if typeSize.isAccessibilitySize {
            // Fixed-height pages and 60pt text cannot both win, and this app
            // has already decided which one loses (WrappedReviewView.
            // accessibleList). One day, two buttons, no gesture.
            steppedDay
        } else {
            carousel
        }
    }

    // MARK: - The pager

    private var carousel: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    dayPage(day)
                        // The gutter belongs to the page, NOT to the scroll
                        // view. `contentMargins` here instead would inset the
                        // content while `containerRelativeFrame` kept sizing
                        // pages to the full container: pages 32pt wider than
                        // the step `.paging` takes, so every swipe drifts and
                        // the strip settles between two days.
                        .padding(.horizontal, Tokens.gutter)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: selected)
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)
        // Escapes the home's gutter so the swipe has the whole width to start
        // in; each page puts that gutter back inside itself, above.
        .padding(.horizontal, -Tokens.gutter)
        // VoiceOver cannot perform a paging swipe, so the days it cannot
        // reach by gesture are reachable as named actions instead.
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Previous day") { step(-1) }
        .accessibilityAction(named: "Next day") { step(1) }
    }

    /// The accessibility-size fallback: today's page (or whichever is
    /// selected), with the two moves the gesture would have made.
    private var steppedDay: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            dayPage(selectedDay)
            HStack(spacing: Tokens.Space.m) {
                Button { step(-1) } label: { Label("Previous day", systemImage: "chevron.left") }
                    .disabled(days.first.map { selectedDay <= $0 } ?? true)
                Button { step(1) } label: { Label("Next day", systemImage: "chevron.right") }
                    .disabled(days.last.map { selectedDay >= $0 } ?? true)
            }
            .font(.amAction)
            .labelStyle(.titleAndIcon)
        }
    }

    // MARK: - A page

    @ViewBuilder
    private func dayPage(_ day: Date) -> some View {
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let content = page(day)
        VStack(alignment: .leading, spacing: 0) {
            slot(day: day, isToday: isToday)
            // The sentence reserves its height the way the slot above does.
            // "You didn't reach for your apps" is one line where "You reached
            // for your apps 23 times today" is two, so without a reservation
            // the plot and the card below it jump 25pt between a busy day and
            // a quiet one.
            //
            // Reserved by a hidden two-line twin in the same font, NOT by
            // `lineLimit(2, reservesSpace: true)`: that limit truncates instead
            // of wrapping, so one notch of Larger Text turned the longest
            // sentence into "You reached for your apps 106 times…" and dropped
            // the word it exists to deliver. A minimum lets a third line
            // happen; a limit forbade it.
            ZStack(alignment: .topLeading) {
                Text(verbatim: "\n")
                    .font(.amHeadline)
                    .hidden()
                    .accessibilityHidden(true)
                StatHeadline(content.headline)
                    // Rolls the count rather than fading it, so the number is
                    // visibly the thing that changed between two days.
                    .contentTransition(.numericText())
            }
            .padding(.top, Tokens.Space.l)
            plot(content.hourly, day: day)
                .padding(.top, Tokens.Space.l)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A `Button`, not a tap gesture: a scroll view already knows to let go of a
    /// button when the touch turns into a swipe, and VoiceOver reads the plot's
    /// own sentence as something it can open.
    @ViewBuilder
    private func plot(_ hourly: [Int], day: Date) -> some View {
        let plot = DotPlot(hourly: hourly,
                           when: DayPhrase.when(day, now: now, calendar: calendar))
        if let onOpenDay {
            Button { onOpenDay(day) } label: { plot.contentShape(Rectangle()) }
                .buttonStyle(.pressable)
                .accessibilityHint("Opens this day in the overview")
        } else {
            plot
        }
    }

    /// The header slot (0073, revised on device). Two lines' worth of height,
    /// always reserved, so the sentence below never walks up the screen
    /// mid-swipe. What fills them changes:
    ///
    /// - **today** — the date line, then "Good evening.", which is the header
    ///   this screen has always had.
    /// - **any other day** — the day's own name in that same display type,
    ///   and no date line above it, because the name IS the date.
    ///
    /// The first cut put a fourteen-tick rail on the second line instead and
    /// kept the date line. Ananta took it off on device: a row of small dots
    /// under a date read as furniture, and the screen's loudest line stopped
    /// saying anything. The day name says the one thing the page is about.
    private func slot(day: Date, isToday: Bool) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            ZStack(alignment: .topLeading) {
                if isToday {
                    Text(day, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.amLabel)
                        .foregroundStyle(Tokens.textSecondary)
                }
            }
            .frame(height: dateLineHeight, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(isToday ? greeting : DayPhrase.display(day, now: now, calendar: calendar))
                .font(.amDisplay)
                .foregroundStyle(Tokens.textPrimary)
                .frame(height: secondLineHeight, alignment: .bottomLeading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, Tokens.Space.m)
    }

    // MARK: - Moving

    private var selectedDay: Date { selected.wrappedValue ?? days.last ?? now }

    private func step(_ delta: Int) {
        guard let index = days.firstIndex(of: selectedDay) else { return }
        let next = index + delta
        guard days.indices.contains(next) else { return }
        withAnimation(.easeInOut(duration: 0.18)) { selected.wrappedValue = days[next] }
    }
}

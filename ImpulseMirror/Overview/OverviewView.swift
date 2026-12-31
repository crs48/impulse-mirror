import SwiftUI
import SwiftData

/// The Overview (0094): how often you reached, over any day, week, month, year
/// or stretch of your own, for all of your apps or some of them, with the words
/// that went with it.
///
/// One page answering what three screens each half-answered. A mirror shows one
/// app and only its last fortnight; the home shows every app and only one day;
/// neither shows a busy hour in full.
///
/// Reading and counting happen in `refresh`, once per change. `body` only lays
/// out what `OverviewPage` already worked out.
struct OverviewView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase
    @State private var place: OverviewPlace
    @State private var apps = OverviewApps()
    @State private var page: OverviewPage?
    @State private var unlocked = false
    /// Set anew each time something may have changed; nil while they are away.
    @State private var recount: UUID?
    @State private var export = ExportDoor()
    @State private var reflectionRouter = ReflectionRouter.shared

    init(_ place: OverviewPlace = OverviewPlace()) {
        _place = State(initialValue: place)
    }

    var body: some View {
        Group {
            if AppLock.shared.isActive && !unlocked {
                lockScreen
            } else {
                content
            }
        }
        .background(Tokens.surface.ignoresSafeArea())
        .navigationTitle("Overview")
        .inlineNavigationTitle()
        .steadyTopBar()
        // `onAppear`, so coming back to the page counts again too.
        .onAppear { refresh() }
        .onChange(of: place) { old, place in
            let page = apps.page(place, in: ctx)
            self.page = page
            if place.turnsPage(from: old) { announce(page.title) }
        }
        // A finished reflection leaves a reach behind it, and the cover it was
        // written on is presented at the app root, which this page cannot see
        // any other way (the home watches it for the same reason).
        .onChange(of: reflectionRouter.pending == nil) { _, dismissed in
            if dismissed { recount = UUID() }
        }
        .onChange(of: scenePhase) { _, phase in
            // Backgrounding re-locks (0054 review), as on every screen that
            // shows the user's own words.
            if AppLock.shouldRelock(on: phase) { unlocked = false }
            recount = phase == .active ? UUID() : nil
        }
        // A moment later, and not while a question is up. An automation may have
        // brought us forward to ask it, or be sending them on to their app, and
        // neither may wait until this page has read a whole year.
        .task(id: recount) {
            guard recount != nil, (try? await Task.sleep(for: .seconds(1))) != nil,
                  reflectionRouter.pending == nil else { return }
            refresh()
        }
        .exportDrawer(export)
    }

    private func refresh() {
        let apps = OverviewApps(in: ctx)
        self.apps = apps
        // On a Mac an app can leave the list in a second window. This page went on
        // asking about it, with no chip lit and no way to put that right.
        let kept = place.filter.kept(among: apps.all)
        if kept != place.filter { place.filter = kept }
        page = apps.page(place, in: ctx)
    }

    private func step(_ direction: Int) {
        place.step(direction, earliest: apps.earliest(place.filter), now: .now)
    }

    /// Tells VoiceOver which period is up now. It stays on the button that was
    /// pressed, and the name changes somewhere else.
    private func announce(_ title: String) {
        var title = AttributedString(title)
        title.accessibilitySpeechAnnouncementPriority = .high   // or the button's own words win
        AccessibilityNotification.Announcement(title).post()
    }

    private var lockScreen: some View {
        ContentUnavailableView {
            Label("Private", systemImage: "lock.fill")
        } description: {
            Text("Your overview is locked. Unlock with \(BiometricLock.uiName) to view it.")
        } actions: {
            Button("Unlock") {
                Task { unlocked = await BiometricLock.authenticate(reason: "View your overview") }
            }
            .buttonStyle(.borderedProminent)
        }
        // No auto-auth on appear: see MirrorView.lockScreen (0054 review, pass 2).
    }

    // MARK: - The page

    private var content: some View {
        ScrollView {
            if let page {
                VStack(alignment: .leading, spacing: 0) {
                    ScaleChips(scale: $place.scale)
                        .padding(.top, Tokens.Space.s)
                    Group {
                        if page.period.scale == .custom { dates } else { stepper(page) }
                    }
                    .padding(.top, Tokens.Space.s)
                    // One app is not a choice.
                    if apps.all.count > 1 {
                        appChips
                            .padding(.top, Tokens.Space.xs)
                    }

                    StatHeadline(page.headline)
                        .padding(.top, Tokens.Space.l)
                    Card {
                        VStack(alignment: .leading, spacing: Tokens.Space.s) {
                            OverviewChart(bars: page.bars, axis: page.period)
                            ForEach([page.barNote, page.comparison, page.blankNote].compactMap { $0 },
                                    id: \.self) { note($0) }
                        }
                        .padding(Tokens.Space.m)
                    }
                    .padding(.top, Tokens.Space.m)

                    if !page.byApp.isEmpty { byApp(page) }
                    if !page.hours.isEmpty { hours(page) }

                    // Two sections for two questions, as on a mirror: why you
                    // reached, and what you noticed once you had left (0087).
                    // Neither is there when it has nothing in it (0067).
                    QuotesSection(title: "Your reflections", quotes: page.words, page: page)
                        .id(place)
                    QuotesSection(title: "What you noticed after closing", quotes: page.closeWords,
                                  page: page)
                        .id(place)

                    if apps.hasReaches { askAI }
                }
                .padding(.horizontal, Tokens.gutter)
                .padding(.bottom, Tokens.Space.l)
            }
        }
    }

    /// The apps, in a row that scrolls, because there can be any number of them.
    ///
    /// Edge to edge, so a chip that does not fit is cut by the screen and says
    /// there is more, rather than being squeezed or cut by a margin.
    private var appChips: some View {
        // The chip to keep in sight. It is what the page is about, and it is not
        // always lit from inside this row: a mirror opens the page on its own
        // app, and so does a row of "By app".
        let lit = apps.all.first { place.filter.contains($0.id) }?.id
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: Tokens.Space.s) {
                    Chip(apps.allTitle, isSelected: place.filter.isAll) { place.filter.clear() }
                    ForEach(apps.all) { app in
                        Chip(apps.names[app.id] ?? app.displayName,
                             isSelected: place.filter.contains(app.id)) {
                            place.filter.toggle(app.id)
                        }
                        .id(app.id)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .contentMargins(.horizontal, Tokens.gutter, for: .scrollContent)
            .padding(.horizontal, -Tokens.gutter)
            .onAppear { if let lit { proxy.scrollTo(lit) } }
            .onChange(of: lit) { _, lit in if let lit { proxy.scrollTo(lit) } }
        }
    }

    private func stepper(_ page: OverviewPage) -> some View {
        HStack(spacing: 0) {
            stepButton("Previous", "chevron.left", alignment: .leading,
                       enabled: page.period.canStepBack(to: apps.earliest(place.filter))) { step(-1) }
            Text(page.title)
                .font(.amLabel)
                .foregroundStyle(Tokens.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            stepButton("Next", "chevron.right", alignment: .trailing,
                       enabled: page.period.canStepForward(now: .now)) { step(1) }
        }
    }

    private func stepButton(_ name: String, _ symbol: String, alignment: Alignment, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.amBody.weight(.semibold))
                .foregroundStyle(enabled ? Tokens.textPrimary : Tokens.textTertiary)
                .frame(minWidth: Tokens.secondaryHeight, minHeight: Tokens.secondaryHeight,
                       alignment: alignment)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(!enabled)
        .accessibilityLabel("\(name) \(place.scale.noun)")
    }

    /// The two dates of a period of one's own, where the other scales have their
    /// stepper. Read from the place, not from the page: a date that has just been
    /// picked has to stay picked while the page is still being counted.
    ///
    /// Side by side, one under the other, and on lines of their own once the words
    /// beside them leave no room: whichever fits first.
    private var dates: some View {
        let now = Date.now   // once, or midnight could fall between two of these
        let earliest = apps.earliest(place.filter)
        let days = OverviewPlace.days(since: earliest, now: now)
        let shown = place.dates(earliest: earliest, now: now)
        let from = picker("From", shown.lowerBound, in: days.lowerBound...shown.upperBound) {
            place.pick(from: $0, to: shown.upperBound)
        }
        let to = picker("To", shown.upperBound, in: shown.lowerBound...days.upperBound) {
            place.pick(from: shown.lowerBound, to: $0)
        }
        // The pickers say these to VoiceOver themselves.
        let (fromName, toName) = (note("From").accessibilityHidden(true), note("To").accessibilityHidden(true))
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Tokens.Space.s) {
                fromName
                from
                toName.padding(.leading, Tokens.Space.s)
                to
            }
            Grid(alignment: .leading, horizontalSpacing: Tokens.Space.s, verticalSpacing: 0) {
                GridRow { fromName; from }
                GridRow { toName; to }
            }
            VStack(alignment: .leading, spacing: 0) {
                fromName
                from
                toName
                to
            }
        }
    }

    private func picker(_ name: String, _ date: Date, in days: ClosedRange<Date>,
                        pick: @escaping (Date) -> Void) -> some View {
        DayField(name: name, date: date, days: days, pick: pick)
            // It never wraps and never shrinks. This is the largest a date can be
            // and still fit a phone 320 points wide: a size up, it pushed the whole
            // page sideways.
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .padding(.vertical, Tokens.Space.xs)
            .frame(minHeight: Tokens.secondaryHeight)
    }

    private func byApp(_ page: OverviewPage) -> some View {
        section(page.byAppTitle) {
            ForEach(page.byApp) { app in
                Button { place.filter.toggleOnly(app.id) } label: {
                    // No chevron: that means a push here, and this stays.
                    AppRow(name: app.name, detail: app.count.formatted(), accessory: .none)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(app.name), \(OverviewPage.reaches(app.count))")
                .accessibilityHint("Shows only \(app.name)")
                if app != page.byApp.last { CardDivider(inset: Tokens.rowDividerInset) }
            }
        }
    }

    /// The hours these reaches fell in, added up over the whole period. Not at
    /// the Day scale, where they are the chart above.
    private func hours(_ page: OverviewPage) -> some View {
        section("When you reach") {
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                if let peak = page.hoursNote { note(peak) }
                // The height a mirror draws its own hours at.
                OverviewChart(bars: page.hours, axis: page.clock, height: 120, moves: false)
            }
            .padding(Tokens.Space.m)
        }
    }

    /// The same drawer Settings opens. It hands over the whole log, so it stands
    /// on its own at the end and says nothing of the period above.
    private var askAI: some View {
        Card {
            CardDoor("Ask an AI about your data") { export.open(ctx) }
                .overlay(alignment: .trailing) {
                    if export.isWriting { ProgressView().padding(.trailing, Tokens.Space.m) }
                }
                .disabled(export.isWriting)
        }
        .padding(.top, Tokens.Space.xl)
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        let content = content()
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title, tone: .strong)
            Card { content }
        }
        .padding(.top, Tokens.Space.xl)
    }

    private func note(_ sentence: String) -> some View {
        Text(sentence)
            .font(.amCaption)
            .foregroundStyle(Tokens.textSecondary)
    }
}

/// All five in sight at every size: on one line at the ordinary size, down to a
/// phone 375 points wide, and on a second when they need one. They scrolled like
/// the apps below, and on a small phone with large text the row ended exactly at
/// "Month": no cut chip, and nothing to say that "Year" was there.
struct ScaleChips: View {
    @Binding var scale: OverviewScale

    var body: some View {
        ChipFlow(spacing: 6) {
            ForEach(OverviewScale.allCases) { choice in
                Chip(choice.title, isSelected: scale == choice, inset: 10) { scale = choice }
            }
        }
    }
}

/// One of the two dates. iOS gives a new date field the width that today's date
/// needs and keeps it: a wider date falls back to its short form ("11/30/26" next
/// to "Dec 29, 2026") and a narrower one stands beside a gap. Any change makes iOS
/// measure again, so the days on offer begin a second early until the field is there.
struct DayField: View {
    let name: String
    let date: Date
    let days: ClosedRange<Date>
    let pick: (Date) -> Void

    /// In the field and not in the page: when the two dates go from side by side to
    /// one under the other, these are new fields, and iOS measures those wrong too.
    @State private var isNew = true

    var body: some View {
        DatePicker(name, selection: Binding(get: { date }, set: pick),
                   in: days.lowerBound.addingTimeInterval(isNew ? -1 : 0)...days.upperBound,
                   displayedComponents: .date)
            .datePickerStyle(.compact)
            .labelsHidden()
            // Not at once: a change made before the first drawing changes nothing.
            .onAppear { DispatchQueue.main.async { isNew = false } }
    }
}

/// A card of the user's own words: the first twenty, and the rest on request.
private struct QuotesSection: View {
    let title: String
    let quotes: [OverviewPage.Quote]
    /// Whose quotes they are: it knows how to say when.
    let page: OverviewPage
    @State private var showsAll = false

    private static let first = 20

    var body: some View {
        if !quotes.isEmpty {
            SectionLabel(title, tone: .strong)
                .padding(.top, Tokens.Space.xl)
            Card {
                VStack(spacing: 0) {
                    rows(quotes.prefix(Self.first))
                    if quotes.count > Self.first {
                        if showsAll { rest } else { CardDoor("Show all") { showsAll = true } }
                    }
                }
            }
            .padding(.top, 12)
        }
    }

    /// Lazy, because a busy year holds thousands of these, and twenty at a time.
    /// A lazy stack guesses at the height of what it has not drawn yet, and row by
    /// row it could be left with the guess: after a quick swipe down, a card of
    /// eight quotes ended in room for three more.
    private var rest: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(stride(from: Self.first, to: quotes.count, by: Self.first)), id: \.self) { start in
                VStack(spacing: 0) { rows(quotes[start...].prefix(Self.first)) }
            }
        }
    }

    private func rows(_ some: ArraySlice<OverviewPage.Quote>) -> some View {
        ForEach(some) { quote in
            QuoteRow(words: quote.text, caption: page.caption(quote), isWhole: true)
            if quote != quotes.last { CardDivider() }
        }
    }
}

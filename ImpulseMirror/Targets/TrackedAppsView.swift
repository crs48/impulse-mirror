import SwiftUI
import SwiftData

/// The mirror catalog (0016/0031): every app you can create a mirror for, and
/// the handful you already have.
///
/// Called "Add a Mirror" rather than "Apps you track" (2026-08-04; title-cased
/// with every other navigation title on 2026-08-07). The old
/// title described the minority of its own contents — nearly every row is an
/// app you do *not* track — and "track" was implementation language leaking
/// out: `isTracked` is the flag, "mirror" is the thing the user has. The rest
/// of the product already says mirror, on the home screen and in the intercept.
///
/// Tapping a row tracks the app if needed and routes into
/// [`AddMirrorFlow`](AddMirrorFlow.swift) — the style, then the setup guide.
/// Tracking leads into making the mirror, it isn't just a checkmark.
/// Untracking is soft: the row and history are kept, the app just drops from
/// the mirror and its generated action goes away; re-tracking restores it.
///
/// 0061 — search-first, on the design system. The row swipe went with the
/// `List`: `.swipeActions` has no equivalent in a `ScrollView`, and untracking
/// already has a more discoverable home on the setup card, which is one tap
/// from any tracked row. Search is the point of the rebuild — the catalog is
/// about to grow past what anyone will scroll.
///
/// The apps on offer are [`SchemeRegistry.known`](../Core/SchemeRegistry.swift).
/// 0059 made that the ceiling, and 0094 took it off for everything else: a mirror
/// can be made for anything with a name, from the row that opens the list or
/// from under any search ([`NameMirrorFlow`](NameMirrorView.swift)). What the
/// person already has beside the catalog, theirs and the custom apps of a
/// pre-0059 build, is listed too (see `rows(for:catalog:)`).
///
/// Reusable from Settings and onboarding — embed it; the host provides navigation.
struct TrackedAppsView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    /// Not private, like `Setup`, so that a test can begin with the cover up.
    @State var setup: Setup?
    @State private var manageTarget: Target?
    // 0078 review — the arrival problem: an intent-driven reflection presents
    // at the ROOT, and a root cover cannot present while this view's own
    // cover or sheet occupies the chain (the guide's test creates exactly that
    // state). When a reflection begins, this view stands down.
    @State private var reflectionRouter = ReflectionRouter.shared

    /// Everything the setup cover opens with, as one value (0094). The two answers
    /// below were flags of their own beside the target, and a cover is built with
    /// the flags of the last render: an app already on the list opened on the style
    /// step after all, with no way to remove it.
    struct Setup: Identifiable {
        let target: Target
        /// Whether it opens on the style step (2026-09-08). True when the tap made
        /// a mirror — a new one, or an untracked row revived — and false when it
        /// only reopened the guide on a mirror that was already tracked. The style
        /// question belongs to creating a mirror; asked again on the way back to a
        /// half-built automation it reads as the screen having forgotten the answer.
        let asksStyle: Bool
        /// Whether it offers the remove row: true only for a mirror that already
        /// existed before the tap. A mirror being *created* has nothing to remove
        /// yet, and the row read as an exit from a task barely started (Ananta,
        /// 2026-08-24) — onboarding's setup has never had one.
        let showsUntrack: Bool
        var id: UUID { target.id }
    }

    /// 0094 — the page for a mirror of the person's own, when one is open.
    @State private var ownPage: NameMirrorFlow.Page?

    /// 0088 — close this screen whenever the setup cover or the manage sheet
    /// closes, rather than returning to the catalog behind it. True only from
    /// the home's add sheet, where the user came to make one mirror: leaving
    /// them standing in a 220-app list cost two dismissals to get back.
    /// Settings keeps the default — it *pushes* this view, so the catalog is
    /// the destination there and popping it would be a surprise.
    ///
    /// **Read directly from each surface's `onDismiss`, not from a flag any
    /// button sets** (review pass, 0088 — see git history on this file for
    /// the version that did it the other way, and the bug that came from it).
    /// `onDismiss` fires no matter how the presentation ends — a button tap,
    /// or an interactive swipe on the manage sheet's medium detent, which a
    /// button-driven flag missed entirely: nothing set it on that path, so
    /// swiping away silently stranded the user in the catalog. Checking this
    /// property directly in `onDismiss` is correct by construction for every
    /// exit, present or future, with nothing left for a new button to forget
    /// to wire up.
    ///
    /// The consequence is honest enough to keep either way: the mirror is
    /// created at tap time regardless of how setup ends, so someone who backs
    /// out half-built, or simply swipes away, still added what they came for
    /// and still wants the home.
    var dismissesAfterSetup = false

    @State private var query = ""
    /// 0065 — set when a mail draft could not be opened, which is the one way
    /// requesting an app can fail.
    @State private var noMailClient = false
    /// Two seconds of "Copied" on the note's button, so the tap has an answer.
    @State private var copiedAddress = false
    @State private var copiedReset: Task<Void, Never>?
    /// Set to close this screen. A flag, because it pushes a page and may read
    /// neither `dismiss` nor `openURL` (`EnvironmentReader`).
    @State private var isDone = false

    /// 0088 — the catalog, built once instead of on every body evaluation.
    ///
    /// `rows` used to be a computed property, so each pass rebuilt all ~145
    /// rows: a `normalize` call and a `Row` allocation per catalog entry, plus
    /// the dictionary of tracked targets. SwiftUI evaluates `body` on every
    /// keystroke, so that whole walk ran per typed character, and
    /// `AppSearch.sections` then sorted and bucketed the result on top of it.
    /// Measured at 3.68x a shape-matched catalog-free screen where it had been
    /// ~2.3x when the guard was written (`AddScreenRenderTests`).
    ///
    /// None of it depends on the query — only on `targets` — so it is rebuilt
    /// when the tracked set changes and read the rest of the time. Searching
    /// now costs one ranking pass over an array that already exists.
    @State private var catalogRows: [Row] = []

    /// The A-Z sectioning of `catalogRows`, cached for the same reason: while
    /// browsing (the common case, and every scroll) the grouping is invariant,
    /// so re-sorting 145 rows per body bought nothing.
    @State private var browseSections: [(title: String, rows: [Row])] = []

    /// What a rebuild keys on. Cheap to compute per body — the user's tracked
    /// targets are a handful of rows, not the catalog — and it changes exactly
    /// when a row's appearance here would: tracked or not, which scheme it
    /// claims, and the name, which the person can change on their own (0094).
    /// `targets` itself is a SwiftData array whose identity churns.
    ///
    /// A hash, not a `[String]` (review pass, 0088): SwiftUI reads this every
    /// body evaluation to feed `onChange`'s equality check, and the original
    /// per-target string interpolation allocated a `String` per tracked app,
    /// every render, only to be thrown away as soon as the comparison
    /// finished. `Hasher` combines the same fields without allocating.
    private var targetsSignature: Int {
        var hasher = Hasher()
        for t in targets {
            hasher.combine(t.id)
            hasher.combine(t.isTracked)
            hasher.combine(t.urlScheme)
            hasher.combine(t.displayName)
        }
        return hasher.finalize()
    }

    private func rebuildCatalog() {
        catalogRows = buildRows()
        browseSections = AppSearch.sections(catalogRows, name: \.name, query: "")
    }

    /// Anchor for the scroll reset below.
    private enum Anchor { static let top = "top" }

    /// True while browsing, false while searching — the rail only makes sense
    /// over an A-Z list.
    private var showsIndex: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// What the rail occupies on the trailing edge: its own width plus a gap.
    /// The content is inset by this so a row's status chip never ends up
    /// underneath the letters.
    private static let indexWidth: CGFloat = 22

    var body: some View {
        catalog
            // A full-screen cover, not a sheet (0078 device feedback,
            // 2026-08-24): the accordion is a screen the user flips open and
            // returns to while building the automation, and doing that inside
            // a drag-dismissable, rubber-banding sheet felt unheld — a drawer
            // inside a drawer. Full screen is also what onboarding shows, so
            // the one setup surface now *presents* the same everywhere too.
            //
            // 0094 — around the whole screen, and nothing may go around it. Inside
            // a `ScrollViewReader`, or before a `navigationDestination(item:)`,
            // SwiftUI builds what a cover shows a second time whenever light turns
            // to dark (iOS 18 and later), and iOS does that to every app that
            // leaves the screen, for the picture in the app switcher. So the steps
            // were gone as soon as somebody went to Shortcuts to follow them, and
            // the verdict of the test with them. `GuideCoverTests` turns the
            // lights off and on.
            .compatFullScreenCover(item: $setup) {
                // 0088 review — fires no matter how the cover closed. See
                // `dismissesAfterSetup`'s own doc for why this checks the
                // property directly instead of a flag each exit had to
                // remember to set.
                finish()
            } content: { setup in
                NavigationStack {
                    // Two steps since 2026-09-08 — the style, then the guide
                    // — so the flow reads the same here as in onboarding. The
                    // cover's chrome (the title, the Close) belongs to the
                    // flow now, because it changes with the step.
                    AddMirrorFlow(target: setup.target,
                                  asksStyle: setup.asksStyle,
                                  onUntrack: setup.showsUntrack ? {
                                      untrackFromSetup(setup.target)
                                      self.setup = nil
                                  } : nil,
                                  onClose: { self.setup = nil })
                }
            }
    }

    @ViewBuilder
    private var catalog: some View {
        // Hoisted above the ZStack so the scroll and the rail share one
        // evaluation. `groups` sorts and buckets all 220 rows; asking for it
        // in both places walked the catalog twice per keystroke.
        let sections = groups
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                ScrollView {
                    // Headers scroll rather than pin. Pinning needs an opaque
                    // background to stop rows showing through the sticky strip,
                    // and that strip then sits directly under a *translucent*
                    // navigation bar — so content stays visible above the
                    // header while being hidden behind it, and each section
                    // swap flickers at the seam. The letter rail is what pinned
                    // headers were there for anyway: it answers "where am I"
                    // without a strip that has to be painted over the scroll.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id(Anchor.top)
                        // 0094 — the way to a mirror that is not in this list,
                        // for people who would never think to search for the TV.
                        // Above the letters, because the bottom of 190 rows is
                        // nowhere. While searching, `nameNote` takes over.
                        if showsIndex { nameRow }
                        ForEach(sections, id: \.title) { section in
                            Section {
                                // No Card. A card earns its keep on the home
                                // screen, where three rows are one group worth
                                // drawing a box around. Here there are 220 rows
                                // in 27 groups, and the boxes become a drumbeat:
                                // two corner radii and 12pt of padding per
                                // section, which is most of the air between the
                                // letters and the apps. A plain list with
                                // hairlines is what a long index wants.
                                ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                                    Button { open(row) } label: { appRow(row) }
                                        .buttonStyle(.plain)
                                    if index < section.rows.count - 1 {
                                        // 0088 review — no leading chip to
                                        // clear any more; the inset lines up
                                        // with the row's own text, which is
                                        // exactly what `catalogRowInset` is.
                                        CardDivider(inset: Tokens.catalogRowInset)
                                            .padding(.trailing, showsIndex ? Self.indexWidth : 0)
                                    }
                                }
                            } header: {
                                SectionLabel(section.title, tone: .strong)
                                    .padding(.top, Tokens.Space.l)
                                    .padding(.bottom, Tokens.Space.xs)
                                    .padding(.leading, Tokens.gutter)
                                    .padding(.trailing, Tokens.gutter + (showsIndex ? Self.indexWidth : 0))
                                    .id(section.title)
                            }
                        }
                        if sections.isEmpty {
                            Text("No apps match \u{201C}\(query)\u{201D}.")
                                .font(.amBody)
                                .foregroundStyle(Tokens.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, Tokens.gutter)
                                .padding(.top, Tokens.Space.xl)
                        }
                        // 0065 — close every search with a hairline, results
                        // or not. Dividers are drawn BETWEEN rows, so the last
                        // result had no bottom edge and a single hit sat in
                        // open paper, reading as floating; "No apps match" had
                        // no edge either (Ananta, 2026-09-08). One line, in
                        // both cases, so the note always sits under something
                        // rather than beside it.
                        if requestableName != nil || nameableQuery != nil {
                            // Two differences when the search found nothing.
                            // The line is inset to the GUTTER, where the prose
                            // above it starts, rather than to `catalogRowInset`
                            // where rows start. And it takes its own top space:
                            // a row gives the line room through `rowHeight`,
                            // prose has none, so without this it sits tight
                            // against "No apps match" (Ananta, 2026-09-08).
                            CardDivider(inset: sections.isEmpty ? Tokens.gutter
                                                                : Tokens.catalogRowInset)
                                .padding(.trailing, showsIndex ? Self.indexWidth : 0)
                                .padding(.top, sections.isEmpty ? Tokens.Space.l : 0)
                        }
                        nameNote
                        // 0065 — the request valve, at the bottom of any
                        // search: the one that found nothing, and the one that
                        // found three apps that were not the one meant. 0059
                        // declined a request surface and 0061 re-declined it at
                        // 145 apps; this reverses both (Ananta, 0065). A name
                        // of their own gets somebody a mirror today (0094); this
                        // is how the app gets one that can open it for them.
                        requestNote
                    }
                    .padding(.bottom, Tokens.Space.l)
                }

                // Hidden while searching: the results are one short list, and
                // an A-Z rail over three rows is furniture pretending to be a
                // control.
                if showsIndex {
                    SectionIndexBar(letters: sections.map(\.title)) { letter in
                        proxy.scrollTo(letter, anchor: .top)
                    }
                    .padding(.trailing, 2)
                }
            }
            .background(Tokens.surface.ignoresSafeArea())
            .searchable(text: $query, prompt: "Search apps")
            .disabled(searchIsAsleep)
            // Reset to the top whenever the results change. Without this the
            // scroll offset survives the query: search from halfway down a
            // 220-app list and the matching rows render above the viewport, so
            // a working search looks like it found nothing.
            .onChange(of: query) { _, _ in
                proxy.scrollTo(Anchor.top, anchor: .top)
            }
            .navigationTitle("Add a Mirror")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { isDone = true } }
            }
            .dismissed(when: isDone)
            // 0088 — the only thing that rebuilds the catalog. `initial: true`
            // seeds it, so there is no separate seeding path to keep in step.
            //
            // This does mean the genuine first pass builds the rows twice: the
            // `groups` fallback builds them to avoid an empty frame, and this
            // fires immediately after. One extra build per screen open is a
            // few milliseconds and buys a much simpler invalidation story.
            // Note it also makes `AddScreenRenderTests`'s steady-state ratio
            // read WORSE than before this optimisation (4.05 vs 3.68): that
            // harness builds a fresh view for every sample, so every sample is
            // a first pass and none of them can ever see the cache. The cache
            // is for a live screen being typed into, which that test does not
            // model.
            .onChange(of: targetsSignature, initial: true) { _, _ in rebuildCatalog() }
            .onChange(of: reflectionRouter.pending) { _, pending in
                if pending != nil {
                    setup = nil
                    manageTarget = nil
                    ownPage = nil
                }
            }
            // 0094 — a mirror of their own: naming one, or the page about using it.
            .navigationDestination(item: $ownPage) { page in
                switch page {
                case .naming(let prefill):
                    NameMirrorFlow(prefill: prefill, onElsewhere: follow,
                                   onConnect: connect, onDone: finish)
                case let .named(target, showsUntrack):
                    NamedMirrorView(target: target,
                                    onConnect: { connect(target) },
                                    onUntrack: showsUntrack ? {
                                        untrackFromSetup(target)
                                        finish()
                                    } : nil,
                                    onDone: finish)
                }
            }
            // 0065 — the one way requesting can fail. Without this the button
            // would simply do nothing on a device with no mail account.
            .alert("No mail account", isPresented: $noMailClient) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("This device has no mail account. The address has been copied, so you can send it from anywhere: \(BugReport.supportAddress)")
            }
            // A working mirror gets the short manage sheet instead: one fact,
            // one act, no instructions. Medium detent — it is a glance, and
            // the catalog staying visible behind it says "nothing left to do".
            //
            // 0088 review — re-picking an app that's already tracked and
            // already verified routes here (`open()`), not to the setup
            // cover, so this needs the same `dismissesAfterSetup` check as
            // that one, not a second copy of it. A first version of this fix
            // used a button-set flag instead of reading the property directly
            // in `onDismiss`, and missed this sheet's own swipe-to-dismiss
            // gesture entirely — nothing sets a flag on a swipe, so it left
            // the user stranded in the catalog on a gesture more natural than
            // finding the Close button. `onDismiss` firing unconditionally,
            // regardless of how the sheet closed, is what a flag can't give
            // you and a direct property read can.
            .sheet(item: $manageTarget) {
                finish()
            } content: { target in
                NavigationStack {
                    MirrorManageView(target: target,
                                     onUntrack: {
                                         untrackFromSetup(target)
                                         manageTarget = nil
                                     })
                        .navigationTitle(target.displayName)
                        .inlineNavigationTitle()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") { manageTarget = nil }
                            }
                        }
                }
                .compatDetents([.medium])
            }
        }
    }

    /// The permanent way in (0094). A row like the home's `AddMirrorRow`: the
    /// plus in a sand chip says it is not one of the apps, and so does the chevron,
    /// because this pushes a page and they open a cover.
    private var nameRow: some View {
        Button { ownPage = .naming(prefill: "") } label: {
            HStack(spacing: Tokens.Space.m) {
                Image(systemName: "plus")
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.onChip)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Tokens.chip)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(CustomMirrorCopy.addRow)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textPrimary)
                    Text(CustomMirrorCopy.addRowDetail)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.amCaption.weight(.semibold))
                    .foregroundStyle(Tokens.textTertiary)
            }
            .padding(.leading, Tokens.gutter)
            .padding(.trailing, Tokens.gutter + Self.indexWidth)
            .padding(.vertical, Tokens.Space.s)
            .frame(minHeight: Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// The same way in, under a search (0094). Under any search and not only
    /// one that found nothing: "TV" finds Apple TV and "book" finds Facebook,
    /// and neither is what somebody typing them had in mind.
    @ViewBuilder
    private var nameNote: some View {
        if let nameableQuery {
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text(CustomMirrorCopy.searchNote)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                noteChip(CustomMirrorCopy.searchChip(nameableQuery), systemImage: "plus") {
                    ownPage = .naming(prefill: nameableQuery)
                }
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, Tokens.Space.l)
        }
    }

    /// The query as a name, when it is one they do not have yet.
    private var nameableQuery: String? {
        showsIndex ? nil : MirrorName.unclaimed(query, among: targets)
    }

    /// The request valve (0065): a note under any active search, not a row.
    ///
    /// It was a row first, reading `Request "<query>"` with a trailing
    /// envelope, and on device that looked like a catalog entry that had lost
    /// its app. A row is the wrong shape: every other row on this screen is an
    /// app you can track, and this one is a sentence about what to do when none
    /// of them is the one you meant.
    ///
    /// The second pass was that sentence with the address as a tinted link and
    /// a bare icon button beside it, which read as iOS rather than as this app
    /// (Ananta, 2026-09-08). A system-blue link and a floating glyph are the
    /// two things `Tokens` has no vocabulary for: it is a closed paper-and-ink
    /// system whose one chip colour is sand. So the note speaks that instead:
    /// ink text and two sand chips, the same idiom as `AppRow`'s letter avatar.
    ///
    /// The third pass took the card back off. Wrapping the note in one did
    /// separate it from the rows, but a filled, shadowed surface next to plain
    /// text on paper outweighed the results it was a footnote to (Ananta, same
    /// day). The hairline above it already does the separating, and it does it
    /// the way the rest of this screen does. 0088's "no cards here" holds after
    /// all, for a reason its own note did not anticipate: on a screen with no
    /// other card, one card is not a group, it is emphasis.
    ///
    /// **Two acts, because one of them can be missing.** `Email` opens a
    /// prefilled draft; `Copy` puts the address on the clipboard for a device
    /// with no mail client, or for somebody who would rather write from a
    /// laptop. The address itself is text rather than a third control: with two
    /// labelled chips underneath, nothing is left to guess about what is
    /// tappable.
    @ViewBuilder
    private var requestNote: some View {
        if let requestableName {
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text("If you can't find the app you're looking for, request it by emailing us:")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(BugReport.supportAddress)
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                HStack(spacing: Tokens.Space.s) {
                    EnvironmentReader(\.openURL) { openURL in
                        noteChip("Email", systemImage: "envelope") { requestApp(openURL) }
                    }
                    noteChip(copiedAddress ? "Copied" : "Copy",
                             systemImage: copiedAddress ? "checkmark" : "doc.on.doc") {
                        copyAddress()
                    }
                }
                .padding(.top, Tokens.Space.xs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Prose sits at the gutter, like "No apps match" above it. The rows
            // are inset further (`catalogRowInset`); this is not a row.
            .padding(.leading, Tokens.gutter)
            .padding(.trailing, Tokens.gutter + (showsIndex ? Self.indexWidth : 0))
            .padding(.top, Tokens.Space.l)
        }
    }

    /// The query, if it is something we could actually put in a subject line.
    ///
    /// Gates the note AND the hairline above it, so an unusable query (a long
    /// paste, say) shows neither rather than offering an Email chip that
    /// silently does nothing: `mailURL` returns nil past `maxLength`, and
    /// `requestApp` would guard-return with no draft, no alert and no ledger
    /// row. That is exactly the dead control the alert exists to prevent.
    private var requestableName: String? {
        AppRequest.normalize(trimmedQuery)
    }

    /// A sand chip, the design system's one chip idiom (`AppRow`'s avatar,
    /// `Tokens.chip` on `Tokens.onChip`). Flat fill, no border, no tint.
    private func noteChip(_ title: String,
                          systemImage: String,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.onChip)
                .padding(.horizontal, Tokens.Space.m)
                .padding(.vertical, Tokens.Space.s)
                .background(Capsule().fill(Tokens.chip))
        }
        .buttonStyle(.plain)
    }

    private func copyAddress() {
        Clipboard.copy(BugReport.supportAddress)
        copiedAddress = true
        // Cancel the previous countdown, or an earlier tap's timer clears a
        // later tap's confirmation and "Copied" flashes for a fraction of the
        // two seconds it promises.
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            copiedAddress = false
        }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Hand the draft to Mail. `openURL` reporting false is the one way this
    /// feature can fail, and without the alert it would present as a button
    /// that does nothing.
    private func requestApp(_ openURL: OpenURLAction) {
        guard let name = requestableName, let mail = AppRequest.mailURL(for: name) else { return }
        openURL(mail) { opened in
            if opened {
                AppRequest.didOpenComposer()
            } else {
                // Copy rather than only apologise: they have just told us they
                // want to send this, and the address is the one thing they need.
                AppRequest.recordNoMailClient()
                copyAddress()
                noMailClient = true
            }
        }
    }

    /// One catalog row (0088 review): `CatalogRow`, not `AppRow` — see that
    /// type's doc for why this list dropped its icon. The status chip is the
    /// only thing that varies per row here now.
    ///
    /// `EquatableCatalogAppRow`, not a plain `CatalogRow` call, is the
    /// cheapest thing tried against the remaining search lag (0088, "try #1
    /// first" — see `RowStatus` for why this is safe rather than a
    /// structural change in disguise).
    private func appRow(_ row: Row) -> some View {
        EquatableCatalogAppRow(name: row.name, status: rowStatus(row))
            .equatable()
            .padding(.trailing, showsIndex ? Self.indexWidth : 0)
    }

    /// The catalog row's content, `Equatable` (0088 review, "try #1 first"):
    /// two consecutive body evaluations that would draw the same name and the
    /// same status get to skip SwiftUI re-diffing that row at all. Plain
    /// value inputs only (`String`, `RowStatus`) so `==` is trivial and free
    /// — no `Row`, no `Target`, nothing that would make comparing two rows
    /// itself the expensive part.
    private struct EquatableCatalogAppRow: View, Equatable {
        let name: String
        let status: RowStatus

        var body: some View {
            CatalogRow(name: name) {
                switch status {
                case .untracked:
                    EmptyView()
                case .onYourList:
                    Text(CustomMirrorCopy.onYourList)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                case .working:
                    Label("Working", systemImage: "checkmark.seal.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.caption).foregroundStyle(.green)
                case .testing:
                    Text("Test")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }

    // MARK: Grouping and search

    /// Alphabetical sections, or one ranked list while searching. The logic
    /// is `AppSearch.sections` so it can be tested without SwiftData.
    private var groups: [(title: String, rows: [Row])] {
        // The very first body evaluation runs before `onChange(initial:)`, so
        // the caches are still empty there. Build directly rather than render
        // an empty catalog for a frame — which reads as "No apps match" on a
        // screen that has 145 of them.
        guard !catalogRows.isEmpty else {
            return AppSearch.sections(buildRows(), name: \.name,
                                      aliases: \.aliases, query: query)
        }
        // Browsing reuses the cached grouping; searching ranks the cached rows.
        // Either way nothing walks `SchemeRegistry.known` here any more.
        //
        // 0065 — only the SEARCH branch reads aliases. Browsing keeps reading
        // the name alone, which is what stops an alias minting a second letter
        // section and moving X out from under X.
        return showsIndex ? browseSections
                          : AppSearch.sections(catalogRows, name: \.name,
                                               aliases: \.aliases, query: query)
    }


    /// A row's status, as data rather than a view (0088 review). Exists so
    /// `EquatableCatalogAppRow` below has something plain and `Equatable` to
    /// compare two rows on — `some View` can't be compared for equality, but
    /// this enum can.
    private enum RowStatus: Equatable {
        case untracked
        case testing
        case working
        case onYourList
    }

    /// Data-driven per-app status (0031): a "Test" chip until the automation fires,
    /// then "✓ working". Untracked apps show nothing at all (2026-08-07): the
    /// whole row is already the button, and a plus glyph repeated down 190 rows
    /// reads as furniture rather than as an invitation. The trailing edge carries
    /// only the states that are actually news. A mirror of the person's own has
    /// nothing to test, so until an automation has fired for it the row only says
    /// that it is there (0094).
    ///
    /// The live lookup (`AutomationVerification.hasFired`) lives here, same as
    /// always — this still runs on every body evaluation, exactly like before.
    /// `.equatable()` was never about skipping this cheap check; it is about
    /// skipping the SwiftUI-internal work of re-diffing a row whose *result*
    /// did not change, which is what turning that result into a plain,
    /// comparable enum makes possible.
    private func rowStatus(_ row: Row) -> RowStatus {
        guard row.isTracked else { return .untracked }
        guard let t = row.target else { return .testing }
        if AutomationVerification.hasFired(targetId: t.id) { return .working }
        return t.isCustom ? .onYourList : .testing
    }

    // MARK: Rows

    /// A unified, stable row: every known app, plus what the person has that the
    /// catalog does not list. Those are the mirrors they named themself (0094), for
    /// as long as they are on the list, and the custom apps of a pre-0059 build,
    /// grandfathered with their history and their automation.
    struct Row: Identifiable {
        /// Catalog rows key on the app **name**; the others key on the target's
        /// UUID (0061).
        ///
        /// Not the scheme, which was the natural key while every entry had one:
        /// the catalog now explicitly permits a schemeless app — it still
        /// tracks, charts, and reviews, only the "Open" shortcut is missing —
        /// and two of those would collide on the empty string. Names are unique
        /// across the catalog by test; they are *not* unique against a mirror
        /// of the person's own that happens to share one, which is why those use
        /// a UUID instead.
        let id: String
        let name: String
        let scheme: String
        let isTracked: Bool
        let target: Target?     // the backing target, if one exists yet
        /// Other names this app answers to (0065). Only searching reads them;
        /// the letter rail and the browse sort never do, so X stays under X.
        var aliases: [String] = []
    }

    private func buildRows() -> [Row] { Self.rows(for: targets) }

    /// Static, and handed its catalog, so a test can put two mirrors with no
    /// address through it (0094).
    static func rows(for targets: [Target],
                     catalog: [SchemeRegistry.Entry] = SchemeRegistry.known) -> [Row] {
        var byScheme: [String: Target] = [:]
        for t in targets where !t.urlScheme.isEmpty { byScheme[t.urlScheme] = t }

        var seen = Set<String>()
        var result: [Row] = []

        // 1) Known apps, in registry order — checked if a tracked target exists.
        for entry in catalog {
            let scheme = SchemeRegistry.normalize(entry.scheme)
            seen.insert(scheme)
            let t = byScheme[scheme]
            result.append(Row(id: entry.name, name: entry.name,
                              scheme: scheme, isTracked: t?.isTracked ?? false, target: t,
                              aliases: entry.aliases))
        }
        // 2) The person's own (0094), and grandfathered custom targets not
        // represented by a known entry (0059).
        //
        // Their own are asked for by what they are, never by scheme: they all
        // share the empty one, and a catalog app with no scheme puts exactly
        // that in `seen`, which would take every one of them off the list.
        //
        // A removed one is not listed. A removed app stays because the catalog is
        // ours, but a name is theirs and may be private, and removing the mirror
        // is the only way they have to take it off this screen. Naming it again
        // brings it back.
        //
        // Keyed by the target's UUID, never its name. Grandfathering dedupes by
        // *scheme*, so a pre-0059 custom app called "Reddit" with its own scheme
        // survives this filter and would collide with the catalog's Reddit now
        // that catalog rows are keyed by name — the same duplicate-id fault the
        // name change was made to fix, arriving from the other direction. Two
        // rows with one label is a cosmetic oddity; two rows with one id is
        // SwiftUI dropping one.
        for t in targets where t.isCustom ? t.isTracked : !seen.contains(t.urlScheme) {
            result.append(Row(id: t.id.uuidString,
                              name: t.displayName,
                              scheme: t.urlScheme, isTracked: t.isTracked, target: t))
        }
        return result
    }

    /// Tap: track the app if needed, then route into its setup card — tracking must
    /// lead into setup, not just flip a checkmark (0031).
    ///
    /// The creation itself, and the `firstTargetAdded` event that goes with it,
    /// live in `MirrorCreation` since 0072 gave onboarding its own picker. Two
    /// screens creating targets is how one emitter of that event silently stops
    /// firing — which this codebase has already done once.
    private func open(_ row: Row) {
        // A row that already has a target re-tracks **that** one, whatever
        // made it. Keying this on "the name is not in the catalog" was wrong:
        // rows are grandfathered by scheme, so a pre-0059 custom app called
        // "Reddit" with its own scheme has a catalog name, fell through to
        // `track`, and — since `track` dedupes by scheme — got a second
        // "Reddit" inserted beside it while the user's own stayed untracked.
        if let t = row.target {
            // Read before retrack flips it: an untracked row being revived is
            // a mirror being created, not one being managed.
            let wasTracked = t.isTracked
            MirrorCreation.retrack(t, in: ctx)
            // Decided at tap time, not render time: a mirror whose automation
            // has fired opens the manage sheet, everything else the setup
            // cover (0078 device feedback — reopening the instructions on a
            // working mirror read as "something is unfinished").
            present(.existing(t, wasTracked: wasTracked), for: t)
            return
        }
        guard let entry = SchemeRegistry.known.first(where: { $0.name == row.name }) else { return }
        present(.creating, for: MirrorCreation.track(entry, in: ctx))
    }

    /// iOS 17 gives the search its keyboard back up to a second later, when the
    /// new app reaches the list underneath. A search that is off cannot take it.
    private var searchIsAsleep: Bool {
        if #available(iOS 18, macOS 15, *) { return false }
        return setup != nil || manageTarget != nil
    }

    /// The one place a route turns into something on screen.
    private func present(_ route: AddMirrorRoute, for target: Target) {
        #if canImport(UIKit)
        // iOS 17 leaves the keyboard of a search up over whatever opens, on top
        // of the very styles to choose from (0094). `searchIsAsleep` keeps it down.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil, from: nil, for: nil)
        #endif
        switch route {
        case .manage:
            manageTarget = target
        case let .setup(asksStyle, showsUntrack):
            setup = Setup(target: target, asksStyle: asksStyle, showsUntrack: showsUntrack)
        case let .named(showsUntrack):
            ownPage = .named(target, showsUntrack: showsUntrack)
        }
    }

    /// A typed name that belongs to something else (0094). An app the catalog knows
    /// opens the way its own row would, so a name typed and a row tapped end up in
    /// the same place. The naming page stays underneath until that has closed.
    private func follow(_ elsewhere: NameMirrorFlow.Elsewhere) {
        switch elsewhere {
        case .app(let entry):
            if let row = catalogRows.first(where: { $0.id == entry.name }) { open(row) }
        case let .existing(target, wasTracked):
            present(.existing(target, wasTracked: wasTracked), for: target)
        }
    }

    /// Connecting one of their own to an app (0094): the walk every app takes.
    private func connect(_ target: Target) {
        present(.creating, for: target)
    }

    /// Where any of these leaves them. Opened from the home to make one mirror,
    /// this screen has done its job; opened from Settings, the list is where they
    /// were.
    private func finish() {
        if dismissesAfterSetup { isDone = true } else { ownPage = nil }
    }

    /// The one account of what untracking from either setup surface does —
    /// the cover and the manage sheet must not drift apart here.
    private func untrackFromSetup(_ target: Target) {
        target.isTracked = false
        target.endObserving()
        Target.pruneResidue(for: target.id)
        ctx.saveRecordingFailure()
    }

}

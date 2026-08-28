import SwiftUI
import SwiftData
import StoreKit

// StoreKit is imported for `Product` display values only — every purchase
// mechanic stays in `StudyPurchase` (the quarantine that file's header
// defends). This view renders prices; it never talks to the store directly.

/// What the paywall says, resolved from the tier and the LIVE store prices —
/// pure, so the tier display logic is a unit test and never a StoreKit
/// exercise (0083 WP8 DoD). Returns nil while the price the CTA must name is
/// unknown: a paywall that cannot state its price shows the retry state, not
/// a guess. The repeat line degrades alone — a missing repeat price drops
/// the "Liked it?" promise (never invent a number) but keeps the
/// anti-subscription line, which is true regardless.
struct PurchaseDisplay: Equatable {
    var title: String
    var cardTitle: String
    var price: String
    var repeatLine: String?
    var cta: String

    static func make(tier: StudyTier,
                     firstPrice: String?,
                     repeatPrice: String?) -> PurchaseDisplay? {
        switch tier {
        case .first:
            guard let firstPrice else { return nil }
            return PurchaseDisplay(
                title: FunnelCopy.purchaseTitleFirst,
                cardTitle: FunnelCopy.priceCardTitleFirst,
                price: firstPrice,
                // Equal prices make "Future studies are $X" redundant under
                // an $X card (2026-08-28: the first study dropped to the
                // repeat price) — the line's surviving job is the
                // no-auto-renewal reassurance.
                repeatLine: (repeatPrice != nil && repeatPrice != firstPrice)
                    ? FunnelCopy.repeatLine(price: repeatPrice!)
                    : FunnelCopy.repeatLineBare,
                cta: FunnelCopy.startCTA(week1: true, price: firstPrice))
        case .repeat:
            guard let repeatPrice else { return nil }
            return PurchaseDisplay(
                title: FunnelCopy.purchaseTitleRepeat,
                cardTitle: FunnelCopy.priceCardTitleRepeat,
                price: repeatPrice,
                repeatLine: FunnelCopy.repeatLineBare,
                cta: FunnelCopy.startCTA(week1: false, price: repeatPrice))
        }
    }
}

/// Step 4 — the purchase (0082 screen 1h): the benefit list, the SAMPLE
/// report peek, the price card, and the two exits. Prices are NEVER
/// hardcoded — the funnel test greps these sources for dollar literals.
///
/// This screen is also the funnel's crash-window healer. `.task` reconciles
/// before anything renders:
/// - a `Study` row already minted for this funnel (killed between minting
///   and advancing) hands straight off to step 5;
/// - a vaulted credit whose transaction minted nothing (killed between
///   `finish()` and minting) mints the study NOW, without a second purchase —
///   the first-study credit is never stranded and never double-charged (0082's
///   resume matrix).
struct OnboardingPurchaseStep: View {
    let choice: StudyCatalog.Choice
    /// The study is minted (state `purchased`); `setupPending` says whether
    /// step 5 is still owed. False means the automation was already verified
    /// (a repeat of a connected app) and the study has already begun.
    var onStarted: (Study, _ setupPending: Bool) -> Void
    /// "Not yet. Keep exploring" — onboarding completes WITHOUT a study.
    var onDecline: () -> Void

    @Environment(\.modelContext) private var ctx

    private enum Prices: Equatable {
        case loading
        case loaded(first: String?, repeat: String?)
        case unavailable
    }

    @State private var prices: Prices = .loading
    @State private var purchasing = false
    @State private var failureNote: String?
    @State private var showingSample = false

    private var store: StudyStore { .shared }

    private var display: PurchaseDisplay? {
        guard case .loaded(let first, let repeatPrice) = prices else { return nil }
        return PurchaseDisplay.make(
            tier: StudyPurchase.tier(history: store),
            firstPrice: first, repeatPrice: repeatPrice)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                FunnelEyebrow(text: FunnelCopy.step(4))
                    .padding(.bottom, Tokens.Space.s)
                OnboardingScreenHeader(
                    title: display?.title ?? FunnelCopy.purchaseTitleFirst,
                    subtitle: FunnelCopy.purchaseSubtitle(choice.appName))

                HStack(alignment: .top, spacing: Tokens.Space.m) {
                    VStack(alignment: .leading, spacing: Tokens.Space.s + 2) {
                        ForEach(FunnelCopy.benefits, id: \.self) { line in
                            benefit(line)
                        }
                    }
                    // The peek is a door, not a picture (2026-08-28): tapping
                    // it opens the full sample — the same SAMPLE-stickered
                    // render browse mode offers, deliberately ungated
                    // (fixture data, no AppLock; see LockedReportView's doc).
                    Button {
                        showingSample = true
                    } label: {
                        SampleReportPeek()
                            .frame(width: 118)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open the sample report")
                }
                .padding(.top, OnboardingScreenHeader.toContent)

                priceCard
                    .padding(.top, Tokens.Space.l)

                if let line = display?.repeatLine {
                    repeatRow(line)
                        .padding(.top, Tokens.Space.s + 2)
                }

                if let failureNote {
                    Text(failureNote)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Tokens.Space.m)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, OnboardingLayout.topInset)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { footer }
        .task { await reconcileThenLoad() }
        .sheet(isPresented: $showingSample) {
            NavigationStack {
                SampleReportView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showingSample = false }
                        }
                    }
            }
        }
    }

    // MARK: - Pieces

    private func benefit(_ line: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(FunnelStyle.accent)
            Text(line)
                .font(.amCaption)
                .foregroundStyle(Tokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var priceCard: some View {
        Card {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(display?.cardTitle ?? FunnelCopy.priceCardTitleFirst)
                        .font(.amBody.weight(.bold))
                        .foregroundStyle(Tokens.textPrimary)
                    Text(FunnelCopy.priceCardCaption)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                }
                Spacer(minLength: Tokens.Space.m)
                VStack(alignment: .trailing, spacing: 2) {
                    switch prices {
                    case .loading:
                        ProgressView()
                            .tint(Tokens.textSecondary)
                    case .loaded:
                        Text(display?.price ?? "")
                            .font(.amHeadline)
                            .foregroundStyle(Tokens.textPrimary)
                        Text(FunnelCopy.priceCaption)
                            .font(.amCaption)
                            .foregroundStyle(Tokens.textTertiary)
                    case .unavailable:
                        Button(FunnelCopy.storeRetry) {
                            prices = .loading
                            Task { await loadPrices() }
                        }
                        .font(.amBody.weight(.semibold))
                        .foregroundStyle(Tokens.textPrimary)
                        .buttonStyle(.pressable)
                    }
                }
            }
            .padding(Tokens.Space.m)
        }
        if case .unavailable = prices {
            Text(FunnelCopy.storeUnavailable)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.s)
        }
    }

    private func repeatRow(_ line: String) -> some View {
        HStack(spacing: Tokens.Space.s + 1) {
            Circle()
                .fill(ReportPalette.accentBar)
                .frame(width: 6, height: 6)
            Text(line)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Tokens.Space.m + 2)
        .padding(.vertical, Tokens.Space.m - 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Tokens.bannerRadius, style: .continuous)
                .fill(Tokens.surfaceRaised.opacity(0.55))
        )
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        ActionStack {
            PrimaryAction(display?.cta
                          ?? FunnelCopy.startCTA(week1: true, price: "\u{2026}")) {
                Task { await purchase() }
            }
            .opacity(display == nil || purchasing ? 0.35 : 1)
            .disabled(display == nil || purchasing)
            Button(FunnelCopy.decline, action: onDecline)
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textSecondary)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.top, Tokens.Space.s)
        }
    }

    // MARK: - Wiring

    /// Heal the crash windows, then load prices. Order matters: a study that
    /// already exists must hand off before the store sheet can be offered a
    /// second sale.
    private func reconcileThenLoad() async {
        // Killed between minting and advancing: the row is the resume point.
        if let study = store.activeStudy, study.stateKind?.isLive == true {
            handOff(study)
            return
        }
        // Killed between finish() and minting: the vaulted credit is real
        // money — mint from it, no second purchase. Only a txn-carrying
        // credit can be matched to "already minted"; a nil-txn credit rides
        // the normal purchase path, where the desk's idempotency protects it.
        if let vault = StudyCreditVault.current(),
           let txn = vault.transactionId,
           !store.containsStudy(purchaseTxnId: txn) {
            if let study = try? mintStudy(purchaseTxnId: txn) {
                handOff(study)
                return
            }
        }
        await loadPrices()
    }

    private func loadPrices() async {
        do {
            let products = try await StudyPurchase.products()
            let byId = Dictionary(uniqueKeysWithValues: products.map { ($0.id, $0) })
            prices = .loaded(
                first: byId[StudyPurchase.firstProductId]?.displayPrice,
                repeat: byId[StudyPurchase.repeatProductId]?.displayPrice)
            if display == nil { prices = .unavailable }
        } catch {
            prices = .unavailable
        }
    }

    private func purchase() async {
        guard !purchasing else { return }
        purchasing = true
        failureNote = nil
        defer { purchasing = false }
        do {
            guard let credit = try await StudyPurchase.purchase(history: store)
            else { return }   // cancelled or pending — not an error
            let study = try mintStudy(purchaseTxnId: credit.transactionId)
            handOff(study)
        } catch {
            // The transaction (if any) is left unfinished on purpose —
            // StoreKit re-delivers it and `resumeUnfinished` settles it, so
            // a bad network minute costs a retry, never a double charge.
            Log.review.error("funnel purchase failed: \(String(describing: error), privacy: .public)")
            failureNote = FunnelCopy.purchaseFailed
        }
    }

    /// Mint the Target (the FIRST row this funnel writes) and the study, and
    /// adopt the baseline answers.
    private func mintStudy(purchaseTxnId: String?) throws -> Study {
        let target = MirrorCreation.track(choice.app.entry, in: ctx)
        return try store.startFunnelStudy(target: target,
                                          packId: choice.packId,
                                          purchaseTxnId: purchaseTxnId)
    }

    /// Step 5, or not (0082 finding 2's gift): a target whose automation has
    /// already fired needs no walk — the study begins on the spot, and that
    /// is the sub-minute repeat experience the pricing depends on.
    private func handOff(_ study: Study) {
        if let targetId = study.target?.id,
           AutomationVerification.hasFired(targetId: targetId),
           store.studyAwaitingAutomation(targetId: targetId) {
            store.beginStudyForVerifiedAutomation(targetId: targetId)
            onStarted(study, false)
        } else {
            onStarted(study, study.stateKind == .purchased)
        }
    }
}

// MARK: - The SAMPLE peek

/// The mini report (1h): a real report document — the dense golden, shipped
/// in the bundle's `Fixtures/` — rendered at thumbnail scale with the SAMPLE
/// sticker. Its title is the user-picked verbatim quote from the golden's
/// share card (gate D3): no generated or curated persona names anywhere,
/// which is why this renders from the document instead of repeating the
/// design board's mock.
struct SampleReportPeek: View {
    /// What the thumbnail draws, extracted once from the golden.
    struct Model: Equatable {
        var appName: String
        var weekIndex: Int
        var byDay: [Int]
        var quote: String

        /// The golden's share-card title quote — D3's user pick, verbatim.
        init?(document: StudyReport) {
            guard let share = document.sections.first(where: { $0.key == .shareCard }),
                  let title = share.blocks?.first(where: { $0.templateID == "share_card.title" }),
                  let quote = title.slots?["title_quote"]
            else { return nil }
            let counts = document.sections.first { $0.key == .counts }
            self.appName = document.meta.appName
            self.weekIndex = document.meta.weekIndex
            self.byDay = counts?.data?.objectValue?["by_day"]?.arrayValue?
                .compactMap(\.intValue) ?? []
            self.quote = quote
        }
    }

    /// The bundled dense golden. Unlike DEBUG's `ReportGoldens` (repo-relative
    /// via `#filePath`), this reads the library the shipping app carries —
    /// the paywall must render on a device that has never seen the repo.
    static func goldenModel(library: StudyPackLibrary? = .bundled) -> Model? {
        guard let library else { return nil }
        let url = library.baseURL
            .appendingPathComponent("Fixtures/report_instagram_dense.golden.json")
        guard let data = try? Data(contentsOf: url),
              let document = try? JSONDecoder().decode(StudyReport.self, from: data)
        else { return nil }
        return Model(document: document)
    }

    var model: Model? = SampleReportPeek.goldenModel()

    var body: some View {
        ZStack(alignment: .topTrailing) {
            card
                .rotationEffect(.degrees(2))
            Text(FunnelCopy.sampleBadge)
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .kerning(0.8)
                .foregroundStyle(FunnelStyle.stickerText)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(FunnelStyle.stickerGround)
                        .overlay(Capsule().strokeBorder(FunnelStyle.stickerBorder,
                                                        lineWidth: 1.5))
                )
                .rotationEffect(.degrees(6))
                .offset(x: 6, y: -10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample study report")
    }

    @ViewBuilder
    private var card: some View {
        if let model {
            VStack(alignment: .leading, spacing: 0) {
                Text(FunnelCopy.sampleEyebrow)
                    .font(.system(size: 6, weight: .bold, design: .rounded))
                    .kerning(0.8)
                    .foregroundStyle(FunnelStyle.accent)
                Text("Week \(model.weekIndex): \(model.appName)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(Tokens.textPrimary)
                    .padding(.top, 2)
                bars(model.byDay)
                    .padding(.top, 6)
                threadLines
                    .padding(.top, 6)
                quoteCard(model.quote)
                    .padding(.top, 7)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Tokens.surfaceRaised)
                    .shadow(color: Tokens.cardShadow, radius: 8, y: 2)
            )
        }
    }

    /// The week's real by-day counts, tiny. The lightest day is gold — the
    /// report's own accent habit (the outlier is the interesting bar).
    private func bars(_ byDay: [Int]) -> some View {
        let peak = max(byDay.max() ?? 1, 1)
        let quiet = byDay.min()
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(byDay.enumerated()), id: \.offset) { _, count in
                RoundedRectangle(cornerRadius: 2)
                    .fill(count == quiet ? ReportPalette.accentBar
                                         : Tokens.chartPrimary)
                    .frame(height: max(6, 24 * CGFloat(count) / CGFloat(peak)))
            }
        }
        .frame(height: 26, alignment: .bottom)
    }

    /// Three thread lines in the report's thread tints — texture, standing
    /// for the reasons section.
    private var threadLines: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(ReportPalette.threadTint(i))
                    .frame(width: CGFloat([90, 70, 52][i]), height: 5)
            }
        }
    }

    private func quoteCard(_ quote: String) -> some View {
        VStack(spacing: 2) {
            Text(FunnelCopy.sampleReflection)
                .font(.system(size: 5, weight: .semibold, design: .rounded))
                .kerning(0.6)
                .foregroundStyle(ReportPalette.CardInk.textDim)
            Text("\u{201C}\(quote)\u{201D}")
                .font(.system(size: 7, weight: .bold, design: .rounded))
                .foregroundStyle(ReportPalette.CardInk.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .padding(.horizontal, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(ReportPalette.CardInk.ground)
        )
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Step 4 · purchase") {
    // Product prices resolve only with a StoreKit configuration; without one
    // the preview shows the loading and store-unavailable states honestly.
    OnboardingPurchaseStep(choice: .previewInstagram(),
                           onStarted: { _, _ in }, onDecline: {})
}

#Preview("SAMPLE peek") {
    SampleReportPeek()
        .padding()
        .background(Tokens.surface)
}
#endif

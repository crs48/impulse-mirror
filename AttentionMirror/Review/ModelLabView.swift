#if DEBUG
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Simulator-friendly copy: the simulator syncs UIPasteboard to the host Mac's
/// clipboard, so one tap here beats share-sheet-to-file-to-select-to-copy.
private enum Clipboard {
    static func copy(_ string: String) {
        #if os(iOS)
        UIPasteboard.general.string = string
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }
}

/// The review quality lab (0040), a DEBUG-only developer screen: run one
/// fixture digest through N models side by side, rate the outputs blind on the
/// five-axis rubric, then reveal which model wrote what. The `TemplateWriter`
/// rides along as an unmarked card in every run; if it ever wins blind, that
/// is the 0038 "don't ship AI" decision gate firing.
struct ModelLabView: View {
    private static let keychainKey = "openrouter.byok"
    /// The model slate survives sessions (plain ids, nothing sensitive) so a
    /// lab session starts where the last one left off.
    private static let selectedModelsKey = "reviewLab.selectedModels"

    // Setup
    @State private var apiKey = KeychainItem.get(keychainKey) ?? ""
    @State private var catalog: [OpenRouterClient.Model] = []
    @State private var catalogError: String?
    @State private var isLoadingCatalog = false
    @State private var selectedModels: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: selectedModelsKey) ?? [])
    @State private var fixtureName = DigestFixtures.names[0]
    /// 0041 — the digest source: hand-authored fixtures, or the developer's own
    /// last 7 days (real counts + log + transcripts, findings empty pre-0037).
    @State private var useRealWeek = false
    @State private var promptVersion = ReviewPrompt.current
    @State private var temperature = 0.6
    // 0046 — on by default: synthesis over the layered document is what a
    // thinking budget is for. The toggle stays for the on/off A/B.
    @State private var allowReasoning = true
    @State private var paragraphMode = false
    // 0045 — deck mode: compose the card manifest, ask for slot copy, lint
    // per slot, and offer the real carousel rendering of every result.
    @State private var deckMode = true
    // 0041 — the layer A/B: strip a layer before rendering to measure whether
    // it earns its tokens (digest-only vs +log vs +reflections).
    @State private var includeReachLog = true
    @State private var includeReflections = true
    // 0046 — the saga run's ablation control. Chained memory is the mode
    // (each model's own reviews feed its later weeks); this omits the
    // past-review layer entirely to answer "does memory help?".
    @State private var memoryOff = false

    // Run
    private enum Phase { case setup, running, rating, revealed }
    @State private var phase = Phase.setup
    @State private var cards: [LabCard] = []
    @State private var ratingIndex = 0
    @State private var runNote: String?
    /// The digest behind the current run, for the week-at-a-glance strip.
    @State private var runDigest: WeeklyDigest?
    // 0046 — saga run state: completed weeks per anonymous arc (the progress
    // ticker), and each week's as-authored digest for the per-week strips.
    @State private var arcProgress: [Int] = []
    @State private var sagaDigests: [String: WeeklyDigest] = [:]

    /// The fixture picker's "run the whole saga" sentinel (0046).
    private static let sagaTag = "Saga — all four weeks"
    private var isSagaRun: Bool { !useRealWeek && fixtureName == Self.sagaTag }

    var body: some View {
        Form {
            switch phase {
            case .setup: setupSections
            case .running: runningSections
            case .rating: ratingSections
            case .revealed: revealedSections
            }
        }
        .navigationTitle("Review Lab")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                switch phase {
                case .setup:
                    // Run lives up here so a long model list never buries it.
                    Button("Run") { Task { await run() } }
                        .disabled(apiKey.isEmpty || selectedModels.isEmpty)
                case .rating:
                    // Skip too, so skimming a run is one thumb in one corner.
                    Button(ratingIndex == cards.count - 1 ? "Skip & reveal" : "Skip") {
                        advance()
                    }
                default:
                    EmptyView()
                }
            }
        }
        .task { await loadCatalog() }
    }

    // MARK: - Setup

    @ViewBuilder private var setupSections: some View {
        Section {
            SecureField("OpenRouter API key", text: $apiKey)
                .noAutocapitalization()
                .onChange(of: apiKey) { _, new in
                    // Keychain, never UserDefaults: this is a credential (0040).
                    new.isEmpty ? KeychainItem.delete(Self.keychainKey)
                                : KeychainItem.set(new, for: Self.keychainKey)
                    // A pasted key arrives as one change; fetch right away.
                    // (Typed keys land via onSubmit or the Load button instead,
                    // so we don't fire a request per keystroke.)
                    if new.hasPrefix("sk-or-"), new.count > 20 {
                        Task { await loadCatalog() }
                    }
                }
                .onSubmit { Task { await loadCatalog() } }
        } header: { Text("Key") } footer: {
            Text("Your own key, stored in the Keychain on this device only. The lab runs on fixture data, never on your real history.")
        }

        Section {
            // Exactly what leaves the device, before anything leaves it.
            NavigationLink("Preview what gets sent") {
                PayloadPreview(document: previewDocument(),
                               systemPrompt: ReviewPrompt.text(version: promptVersion))
            }
            // 0045 — the wrapped carousel with the deterministic template
            // deck: the whole card UI is exercisable offline, no key needed.
            NavigationLink("Preview card deck (template)") { templateDeckPreview }
        } footer: {
            Text("The system prompt and the one data message, rendered from the current source and layer toggles. The deck preview renders the current digest through the template floor.")
        }

        Section {
            Toggle("Use my real week", isOn: $useRealWeek)
            if !useRealWeek {
                Picker("Week", selection: $fixtureName) {
                    // 0046 — 17 fixtures need sections to stay navigable.
                    ForEach(DigestFixtures.families, id: \.title) { family in
                        Section(family.title) {
                            if family.title == "Saga" {
                                Text(Self.sagaTag).tag(Self.sagaTag)
                            }
                            ForEach(family.names, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
            }
            Toggle("Include reach log", isOn: $includeReachLog)
            Toggle("Include reflections", isOn: $includeReflections)
            if isSagaRun {
                Toggle("Memory off (ablation)", isOn: $memoryOff)
            }
        } header: { Text(useRealWeek ? "Source: your last 7 days" : "Fixture") } footer: {
            if let note = runNote { Text(note) }
            else if useRealWeek {
                Text("Real counts, log and reflection transcripts from this device, through the selection policy. Findings stay empty until the insight engine lands. Sensitive apps and turns are excluded.")
            } else if isSagaRun {
                Text(memoryOff
                     ? "Runs weeks 1–4 per model with no past-review layer: the ablation control."
                     : "Runs weeks 1–4 per model, chained: each generated review becomes the next week's past-review notes, exactly as the production memory loop will work. The payload preview shows week 4 as authored; notes exist only at run time.")
            }
        }

        Section {
            if isLoadingCatalog {
                ProgressView("Loading catalog…")
            } else if let err = catalogError {
                Text(err).foregroundStyle(.secondary)
                Button("Retry") { Task { await loadCatalog() } }
            } else if catalog.isEmpty {
                if apiKey.isEmpty {
                    Text("Enter a key to load the catalog.").foregroundStyle(.secondary)
                } else {
                    Button("Load models") { Task { await loadCatalog() } }
                }
            } else {
                ForEach(catalog) { model in
                    Button {
                        if selectedModels.contains(model.id) { selectedModels.remove(model.id) }
                        else { selectedModels.insert(model.id) }
                        UserDefaults.standard.set(Array(selectedModels).sorted(),
                                                  forKey: Self.selectedModelsKey)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(model.name).foregroundStyle(.primary)
                                Text(Self.priceLine(model))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selectedModels.contains(model.id) {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
        } header: { Text("Models (\(selectedModels.count) selected)") } footer: {
            Text("Catalog filtered to models that support structured outputs, sorted by name so providers group together.")
        }

        Section("Prompt and sampling") {
            Picker("Prompt", selection: $promptVersion) {
                ForEach(ReviewPrompt.versions, id: \.self) { Text($0).tag($0) }
            }
            Picker("Temperature", selection: $temperature) {
                Text("0.4").tag(0.4); Text("0.6").tag(0.6); Text("0.8").tag(0.8)
            }
            Toggle("Card deck slots (0045)", isOn: $deckMode)
            Toggle("Paragraph mode (A/B arm)", isOn: $paragraphMode)
            Toggle("Allow reasoning", isOn: $allowReasoning)
        }

        ratingsFooter
    }

    // MARK: - Running

    @ViewBuilder private var runningSections: some View {
        if isSagaRun {
            // The per-job ticker: one line per anonymous writer arc.
            Section {
                ProgressView("Asking \(selectedModels.count) models × \(DigestFixtures.sagaNames.count) weeks…")
                ForEach(arcProgress.indices, id: \.self) { i in
                    Text(arcProgress[i] >= DigestFixtures.sagaNames.count
                         ? "model \(i + 1) of \(arcProgress.count) · done"
                         : "model \(i + 1) of \(arcProgress.count) · week \(arcProgress[i] + 1) of \(DigestFixtures.sagaNames.count)")
                        .font(.footnote).foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        } else {
            ProgressView("Asking \(selectedModels.count) models…")
        }
    }

    // MARK: - Rating (blind)

    @ViewBuilder private var ratingSections: some View {
        // The week the reviews describe, at a glance. Doubles as the
        // grounding reference while scoring the Grounded axis. In a saga
        // run this is the CURRENT card's week, not the run's last week.
        if ratingIndex < cards.count,
           let digest = cards[ratingIndex].weekName.flatMap({ sagaDigests[$0] }) ?? runDigest {
            Section(cards[ratingIndex].weekName.map { "The week · \($0)" } ?? "The week") {
                WeekStrip(digest: digest)
            }
        }
        if ratingIndex < cards.count {
            let card = cards[ratingIndex]
            Section(ratingHeader(for: card)) {
                if let error = card.error {
                    // Still blind (no model name); rating a failure is pointless,
                    // so the axes are skipped and the error rides the export.
                    Label(error, systemImage: "xmark.octagon")
                        .font(.callout).foregroundStyle(.red)
                } else {
                    // Blind: no model name anywhere until every card is rated.
                    ReviewCardBody(review: card.review)
                    if !card.lint.passed { LintBadge(verdict: card.lint) }
                    // 0045 — still blind: the carousel shows the deck, not
                    // the writer. Rate what the product would actually render.
                    if deckMode, let digest = runDigest {
                        NavigationLink("View as cards") {
                            WrappedReviewView(deck: .build(digest: digest, review: card.review),
                                              digest: digest)
                        }
                    }
                }
            }
            if card.error == nil {
                Section {
                    AxisPicker(label: "Grounded", value: bind(\.grounded))
                    AxisPicker(label: "Tone", value: bind(\.tone))
                    AxisPicker(label: "Specific", value: bind(\.specific))
                    AxisPicker(label: "Fresh", value: bind(\.fresh))
                    AxisPicker(label: "Human", value: bind(\.human))
                } header: { Text("Rate it") } footer: {
                    // 0047 — the Tone anchor under the curator voice.
                    // 0049 — the stranger test, on Specific: read every
                    // line as someone who sees only this card.
                    Text("Tone 5 = light and warm, states what happened, zero editorializing. A joke the writer added (not quoted from the person) caps Tone at 2. A line a stranger couldn't parse caps Specific at 2.")
                }
                if isLastOfArc(card) {
                    // One per arc, asked while the progression is fresh (0046).
                    Section {
                        AxisPicker(label: "Arc", value: bindArc())
                    } footer: {
                        Text("Read in order, did the four weeks progress — continuity narrated, reversals called out, no rediscoveries?")
                    }
                }
            }
            Section {
                // Skim mode lives in the toolbar (top right): Skip advances
                // without scores, and a skipped card is simply not persisted,
                // so the ratings dataset never carries zeros.
                Button(ratingIndex == cards.count - 1 ? "Finish and reveal" : "Next review") {
                    advance()
                }
                .disabled(card.error == nil &&
                          !(card.scores.complete && (!isLastOfArc(card) || card.arcScore > 0)))
            }
        }
    }

    /// Blind but oriented: the rater knows which anonymous arc and which
    /// week they are on, never which model.
    private func ratingHeader(for card: LabCard) -> String {
        guard let arc = card.arcIndex, let week = card.weekIndex else {
            return "Review \(ratingIndex + 1) of \(cards.count)"
        }
        return "Model \(String(UnicodeScalar(65 + arc % 26)!)) · week \(week + 1) of \(DigestFixtures.sagaNames.count)"
    }

    private func isLastOfArc(_ card: LabCard) -> Bool {
        card.weekIndex == DigestFixtures.sagaNames.count - 1
    }

    // MARK: - Revealed

    @ViewBuilder private var revealedSections: some View {
        if isSagaRun {
            sagaRevealSections
        } else {
            if let digest = runDigest {
                Section("The week") { WeekStrip(digest: digest) }
            }
            ForEach(cards) { card in
                Section {
                    if let error = card.error {
                        Label(error, systemImage: "xmark.octagon")
                            .font(.callout).foregroundStyle(.red)
                    } else {
                        ReviewCardBody(review: card.review)
                        if !card.lint.passed { LintBadge(verdict: card.lint) }
                        if deckMode, let digest = runDigest {
                            NavigationLink("View as cards") {
                                WrappedReviewView(deck: .build(digest: digest, review: card.review),
                                                  digest: digest)
                            }
                        }
                    }
                    Text(card.metricsLine).font(.caption2).foregroundStyle(.secondary)
                } header: {
                    Text(card.error == nil ? "\(card.displayName) · \(card.scores.summary)"
                                           : "\(card.displayName) · failed")
                }
            }
        }
        Section {
            Button("New run") { phase = .setup; cards = []; runNote = nil }
        }
        ratingsFooter
    }

    /// The stitched feed (0046): one named section per writer, each a
    /// swipeable carousel of its four weeks — the whole saga, every model,
    /// one screen, so progression is judged the way users will live it.
    @ViewBuilder private var sagaRevealSections: some View {
        let arcs = Dictionary(grouping: cards) { $0.arcIndex ?? 0 }
            .sorted { $0.key < $1.key }
        ForEach(arcs, id: \.key) { _, arcCards in
            let weeksInOrder = arcCards.sorted { ($0.weekIndex ?? 0) < ($1.weekIndex ?? 0) }
            Section {
                TabView {
                    ForEach(weeksInOrder) { card in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                if let name = card.weekName {
                                    Text(name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                if let digest = card.weekName.flatMap({ sagaDigests[$0] }) {
                                    WeekStrip(digest: digest)
                                }
                                if let error = card.error {
                                    Label(error, systemImage: "xmark.octagon")
                                        .font(.callout).foregroundStyle(.red)
                                } else {
                                    ReviewCardBody(review: card.review)
                                    if !card.lint.passed { LintBadge(verdict: card.lint) }
                                    if deckMode,
                                       let digest = card.weekName.flatMap({ sagaDigests[$0] }) {
                                        NavigationLink("View as cards") {
                                            WrappedReviewView(
                                                deck: .build(digest: digest, review: card.review),
                                                digest: digest)
                                        }
                                    }
                                }
                                Text(card.metricsLine)
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            // Clear the page dots.
                            .padding(.bottom, 28)
                        }
                    }
                }
                #if os(iOS)
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                #endif
                .frame(height: 470)
            } header: {
                Text(sagaArcHeader(weeksInOrder))
            }
        }
    }

    private func sagaArcHeader(_ arcCards: [LabCard]) -> String {
        let name = arcCards.first?.displayName ?? "?"
        let arcScore = arcCards.last?.arcScore ?? 0
        let failures = arcCards.filter { $0.error != nil }.count
        var parts = [name]
        if arcScore > 0 { parts.append("Arc \(arcScore)/5") }
        if failures > 0 { parts.append("\(failures) failed") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var ratingsFooter: some View {
        Section {
            let store = LabRatingStore.shared
            Text("\(store.ratings.count) ratings recorded")
                .font(.footnote).foregroundStyle(.secondary)
            Button {
                Clipboard.copy(store.jsonString())
                copiedRatings = true
            } label: {
                Label(copiedRatings ? "Copied" : "Copy ratings JSON",
                      systemImage: copiedRatings ? "checkmark" : "doc.on.doc")
            }
            .disabled(store.ratings.isEmpty)
            NavigationLink("View ratings JSON") { RatingsViewer() }
                .disabled(store.ratings.isEmpty)
            ShareLink(item: store.fileURL) { Label("Export ratings file", systemImage: "square.and.arrow.up") }
                .disabled(store.ratings.isEmpty)
        }
    }
    @State private var copiedRatings = false

    // MARK: - Actions

    private func loadCatalog() async {
        guard !apiKey.isEmpty, catalog.isEmpty, !isLoadingCatalog else { return }
        isLoadingCatalog = true
        defer { isLoadingCatalog = false }
        do {
            let all = try await OpenRouterClient(apiKey: apiKey).models()
            // Name sort groups a provider's models together (names lead with
            // the provider, e.g. "OpenAI: GPT..."); prices stay on each row.
            catalog = all.filter(\.supportsStructuredOutputs)
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            catalogError = catalog.isEmpty ? "Catalog loaded but no structured-output models found." : nil
            // Drop remembered ids that have left the catalog, so the selected
            // count never promises models a run can't include.
            let available = Set(catalog.map(\.id))
            let pruned = selectedModels.intersection(available)
            if pruned != selectedModels {
                selectedModels = pruned
                UserDefaults.standard.set(Array(pruned).sorted(),
                                          forKey: Self.selectedModelsKey)
            }
        } catch {
            catalogError = "Catalog failed: \(error)"
        }
    }

    /// The template deck for the current digest, rendered as the real
    /// carousel (0045) — the debug path for the whole wrapped UI.
    @ViewBuilder private var templateDeckPreview: some View {
        if let digest = currentDigest() {
            WrappedReviewView(deck: .template(for: digest), digest: digest)
        } else {
            ContentUnavailableView("No digest",
                                   systemImage: "rectangle.on.rectangle.slash",
                                   description: Text(useRealWeek
                                       ? "No counted reaches in the last 7 days."
                                       : "Fixture failed to load."))
        }
    }

    /// The digest the current settings would send, or nil if it can't be built.
    /// For the saga run this is the showcase week as authored — the injected
    /// past-review notes exist only once the chain is running.
    @MainActor
    private func currentDigest() -> WeeklyDigest? {
        // `try?` is right here and only here: the lab is a DEBUG surface where a
        // failed fetch shows as an empty picker, and the developer is looking at it.
        var loaded = useRealWeek
            ? ((try? RealWeekDigest.build(ctx: AppDatabase.shared.context)) ?? nil)
            : try? DigestFixtures.load(isSagaRun ? DigestFixtures.sagaNames.last!
                                                 : fixtureName)
        // The layer A/B (0041): strip before rendering so the request is
        // exactly what the toggles claim.
        if !includeReachLog { loaded?.reachLog = nil }
        if !includeReflections { loaded?.reflections = nil }
        return loaded
    }

    @MainActor
    private func previewDocument() -> String {
        guard let digest = currentDigest() else {
            return useRealWeek ? "No counted reaches in the last 7 days."
                               : "Fixture failed to load."
        }
        return DigestDocument.render(digest)
    }

    private func run() async {
        if isSagaRun { await runSaga(); return }
        guard let digest = currentDigest() else {
            runNote = useRealWeek ? "No counted reaches in the last 7 days."
                                  : "Fixture failed to load."
            return
        }
        // The floor lives in front of every writer (0038): a thin week shows
        // "no review", in the lab exactly as it would in the product.
        guard digest.meetsEvidenceFloor else {
            runNote = "Below the evidence floor (\(digest.totalReaches) reaches). No review this week, and that is the correct output."
            return
        }
        runDigest = digest
        phase = .running
        let client = OpenRouterClient(apiKey: apiKey)
        let prompt = ReviewPrompt.text(version: promptVersion)
        let models = catalog.filter { selectedModels.contains($0.id) }
        let temp = temperature, reasoning = allowReasoning, paragraph = paragraphMode
        // 0045 — deck mode: same manifest for every model (and the template),
        // so the decks are comparable card for card.
        let manifest = deckMode ? CardComposer.manifest(for: digest) : nil

        var results: [LabCard] = []
        await withTaskGroup(of: LabCard?.self) { group in
            for model in models {
                group.addTask {
                    do {
                        let g = try await client.generate(
                            digest: digest, systemPrompt: prompt, model: model,
                            temperature: temp, allowReasoning: reasoning,
                            paragraphMode: paragraph, manifest: manifest)
                        return LabCard(source: model.id, displayName: model.name,
                                       review: g.review,
                                       lint: Self.lint(g.review, digest: digest,
                                                       manifest: manifest),
                                       inputTokens: g.promptTokens,
                                       outputTokens: g.completionTokens,
                                       reasoningTokens: g.reasoningTokens,
                                       costUSD: g.costUSD, latencyMs: g.latencyMs,
                                       costWasReported: g.costWasReported)
                    } catch {
                        let message = (error as? ReviewError)?.description
                            ?? error.localizedDescription
                        return LabCard(source: model.id, displayName: model.name,
                                       review: .empty, lint: .init(),
                                       inputTokens: 0, outputTokens: 0,
                                       costUSD: 0, latencyMs: 0,
                                       costWasReported: false, error: message)
                    }
                }
            }
            for await card in group { if let card { results.append(card) } }
        }
        // The unmarked template card, in every run (0038 decision gate). In
        // deck mode it carries slots too, so its carousel is indistinguishable.
        if var templated = try? await TemplateWriter().write(digest) {
            if let manifest {
                let deck = TemplateWriter.deckCopy(for: digest, manifest: manifest)
                templated.cards = deck.copy
                templated.archetype = deck.archetype.rawValue
            }
            results.append(LabCard(source: "template", displayName: "Template (no AI)",
                                   review: templated,
                                   lint: Self.lint(templated, digest: digest,
                                                   manifest: manifest),
                                   inputTokens: 0, outputTokens: 0, costUSD: 0,
                                   latencyMs: 0, costWasReported: false))
        }
        cards = results.shuffled()
        ratingIndex = 0
        phase = .rating
    }

    // MARK: - The saga run (0046)

    /// Weeks 1→4 per writer: sequential within a writer because chained
    /// memory depends on the prior week's output, concurrent across writers.
    /// The template floor rides as one more anonymous arc, and writer order
    /// is shuffled so arc position carries no signal at rating time.
    private func runSaga() async {
        guard let weeks = try? DigestFixtures.sagaNames.map({
            (name: $0, digest: try DigestFixtures.load($0))
        }) else {
            runNote = "Saga fixtures failed to load."
            return
        }
        sagaDigests = Dictionary(uniqueKeysWithValues: weeks.map { ($0.name, $0.digest) })
        runDigest = weeks.last?.digest
        let models = catalog.filter { selectedModels.contains($0.id) }
        let writers: [OpenRouterClient.Model?] = (models + [nil]).shuffled()
        arcProgress = Array(repeating: 0, count: writers.count)
        phase = .running
        let client = OpenRouterClient(apiKey: apiKey)
        let prompt = ReviewPrompt.text(version: promptVersion)
        // Snapshot the knobs on the main context, like run() does.
        let config = SagaConfig(temperature: temperature, allowReasoning: allowReasoning,
                                includeLog: includeReachLog,
                                includeReflections: includeReflections,
                                memoryOff: memoryOff, deckMode: deckMode)

        var results: [LabCard] = []
        await withTaskGroup(of: [LabCard].self) { group in
            for (arcIndex, model) in writers.enumerated() {
                group.addTask {
                    await sagaArc(arcIndex: arcIndex, model: model, weeks: weeks,
                                  client: client, prompt: prompt, config: config)
                }
            }
            for await arc in group { results.append(contentsOf: arc) }
        }
        // Arcs in their shuffled order, weeks in reading order inside each.
        cards = results.sorted {
            ($0.arcIndex ?? 0, $0.weekIndex ?? 0) < ($1.arcIndex ?? 0, $1.weekIndex ?? 0)
        }
        ratingIndex = 0
        phase = .rating
    }

    private struct SagaConfig: Sendable {
        let temperature: Double
        let allowReasoning: Bool
        let includeLog: Bool
        let includeReflections: Bool
        let memoryOff: Bool
        let deckMode: Bool
    }

    /// One writer's four weeks. `model == nil` is the template floor.
    private func sagaArc(arcIndex: Int, model: OpenRouterClient.Model?,
                         weeks: [(name: String, digest: WeeklyDigest)],
                         client: OpenRouterClient, prompt: String,
                         config: SagaConfig) async -> [LabCard] {
        var notes: [String] = []
        var cards: [LabCard] = []

        for (weekIndex, week) in weeks.enumerated() {
            var digest = week.digest
            if !config.includeLog { digest.reachLog = nil }
            if !config.includeReflections { digest.reflections = nil }
            if !config.memoryOff, !notes.isEmpty { digest.pastReviews = notes }
            // 0045×0046 — each week earns its own deck.
            let manifest = config.deckMode ? CardComposer.manifest(for: digest) : nil

            var noteReview: WeeklyReview?
            var standIn = false
            if let model {
                do {
                    let g = try await client.generate(
                        digest: digest, systemPrompt: prompt, model: model,
                        temperature: config.temperature,
                        allowReasoning: config.allowReasoning,
                        manifest: manifest)
                    cards.append(LabCard(source: model.id, displayName: model.name,
                                         review: g.review,
                                         lint: Self.lint(g.review, digest: digest,
                                                         manifest: manifest),
                                         inputTokens: g.promptTokens,
                                         outputTokens: g.completionTokens,
                                         reasoningTokens: g.reasoningTokens,
                                         costUSD: g.costUSD, latencyMs: g.latencyMs,
                                         costWasReported: g.costWasReported,
                                         arcIndex: arcIndex, weekIndex: weekIndex,
                                         weekName: week.name))
                    noteReview = g.review
                } catch {
                    let message = (error as? ReviewError)?.description
                        ?? error.localizedDescription
                    cards.append(LabCard(source: model.id, displayName: model.name,
                                         review: .empty, lint: .init(),
                                         inputTokens: 0, outputTokens: 0,
                                         costUSD: 0, latencyMs: 0,
                                         costWasReported: false, error: message,
                                         arcIndex: arcIndex, weekIndex: weekIndex,
                                         weekName: week.name))
                    // A failed week must not sink the arc: the deterministic
                    // floor stands in for its memory slot, marked as such.
                    noteReview = try? await TemplateWriter().write(digest)
                    standIn = noteReview != nil
                }
            } else if var review = try? await TemplateWriter().write(digest) {
                // The unmarked template arc (0038 decision gate), week by
                // week. In deck mode it carries slots too, like run() does.
                if let manifest {
                    let deck = TemplateWriter.deckCopy(for: digest, manifest: manifest)
                    review.cards = deck.copy
                    review.archetype = deck.archetype.rawValue
                }
                cards.append(LabCard(source: "template", displayName: "Template (no AI)",
                                     review: review,
                                     lint: Self.lint(review, digest: digest,
                                                     manifest: manifest),
                                     inputTokens: 0, outputTokens: 0,
                                     costUSD: 0, latencyMs: 0,
                                     costWasReported: false,
                                     arcIndex: arcIndex, weekIndex: weekIndex,
                                     weekName: week.name))
                noteReview = review
            }

            if let noteReview {
                let note = pastReviewNote(from: noteReview, weekEnding: digest.weekEnding)
                // Newest first, capped at 3 (0042's window).
                notes.insert(standIn ? "(template stand-in) " + note : note, at: 0)
                notes = Array(notes.prefix(3))
            }
            await MainActor.run { arcProgress[arcIndex] += 1 }
        }
        return cards
    }

    private func advance() {
        if ratingIndex < cards.count - 1 { ratingIndex += 1; return }
        // All seen: persist the rated and the failed, then reveal names.
        // Skipped cards (no scores, no error) stay out of the dataset.
        let layers = [includeReachLog ? "log" : nil,
                      includeReflections ? "reflections" : nil]
            .compactMap(\.self).joined(separator: "+")
        let rows = cards.filter { $0.error != nil || $0.scores.complete }.map { card in
            LabRating(fixture: useRealWeek ? "real-week" : (card.weekName ?? fixtureName),
                      model: card.source,
                      promptVersion: promptVersion, temperature: temperature,
                      paragraphMode: paragraphMode,
                      grounded: card.scores.grounded, tone: card.scores.tone,
                      specific: card.scores.specific, fresh: card.scores.fresh,
                      human: card.scores.human, lintPassed: card.lint.passed,
                      inputTokens: card.inputTokens, outputTokens: card.outputTokens,
                      costUSD: card.costUSD, latencyMs: card.latencyMs, ratedAt: Date(),
                      error: card.error,
                      layers: layers.isEmpty ? "numbers" : layers,
                      weekName: card.weekName,
                      memoryMode: card.weekName == nil ? nil : (memoryOff ? "off" : "chained"),
                      arcScore: card.arcScore > 0 ? card.arcScore : nil)
        }
        LabRatingStore.shared.append(rows)
        phase = .revealed
    }

    /// The one lint call for both modes: per-slot deck lint when a manifest
    /// exists, the 0040 prose lint otherwise. Nonisolated: pure function,
    /// called from the task-group workers.
    private nonisolated static func lint(_ review: WeeklyReview, digest: WeeklyDigest,
                                         manifest: [CardManifestEntry]?) -> ReviewLint.Verdict {
        if let manifest {
            return ReviewLint.checkDeck(review, against: digest, manifest: manifest)
        }
        return ReviewLint.check(review, against: digest)
    }

    private func bind(_ path: WritableKeyPath<LabCard.Scores, Int>) -> Binding<Int> {
        Binding(get: { cards[ratingIndex].scores[keyPath: path] },
                set: { cards[ratingIndex].scores[keyPath: path] = $0 })
    }

    /// The per-arc score lives on the arc's last card (0046).
    private func bindArc() -> Binding<Int> {
        Binding(get: { cards[ratingIndex].arcScore },
                set: { cards[ratingIndex].arcScore = $0 })
    }

    private static func priceLine(_ m: OpenRouterClient.Model) -> String {
        String(format: "$%.2f in / $%.2f out per 1M · %@",
               m.promptPricePerToken * 1_000_000,
               m.completionPricePerToken * 1_000_000, m.id)
    }
}

// MARK: - Card model

private struct LabCard: Identifiable {
    struct Scores {
        var grounded = 0, tone = 0, specific = 0, fresh = 0, human = 0
        var complete: Bool { [grounded, tone, specific, fresh, human].allSatisfy { $0 > 0 } }
        var summary: String {
            complete ? "G\(grounded) T\(tone) S\(specific) F\(fresh) H\(human)" : "unrated"
        }
    }

    let id = UUID()
    let source: String        // model id, or "template"
    let displayName: String   // shown only after reveal
    let review: WeeklyReview
    let lint: ReviewLint.Verdict
    let inputTokens: Int
    let outputTokens: Int
    var reasoningTokens: Int? = nil
    let costUSD: Double
    let latencyMs: Int
    let costWasReported: Bool
    var error: String? = nil
    // 0046 — saga run bookkeeping: which anonymous arc and week this card
    // belongs to, and the one per-arc score (held by the arc's last card).
    var arcIndex: Int? = nil
    var weekIndex: Int? = nil
    var weekName: String? = nil
    var arcScore = 0
    var scores = Scores()

    var metricsLine: String {
        if error != nil { return "no response" }
        if source == "template" { return "deterministic, free, offline" }
        // Reasoning tokens bill inside the out count; itemized where the
        // provider reports them (0046) so their cost share is visible.
        let thinking = reasoningTokens.map { " (\($0) thinking)" } ?? ""
        return String(format: "%d in / %d out%@ tokens · $%.5f%@ · %dms",
                      inputTokens, outputTokens, thinking, costUSD,
                      costWasReported ? "" : " (est)", latencyMs)
    }
}

/// Exactly what would be sent (0041): the system prompt and the single data
/// message, verbatim. Worth having for its own sake at ship time too, when the
/// consent screen has to be able to answer "what do you send?" honestly.
private struct PayloadPreview: View {
    let document: String
    let systemPrompt: String
    @State private var copied = false

    /// Rough only. Byte-based; the real count comes back in usage after a run.
    private var approxTokens: Int { (document.count + systemPrompt.count) / 4 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("Roughly \(approxTokens) tokens, both messages",
                      systemImage: "number")
                    .font(.caption).foregroundStyle(.secondary)
                block("System prompt", systemPrompt)
                block("Data message", document)
            }
            .padding()
        }
        .navigationTitle("What gets sent")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(copied ? "Copied" : "Copy") {
                    Clipboard.copy("SYSTEM:\n\(systemPrompt)\n\nUSER:\n\(document)")
                    copied = true
                }
            }
        }
    }

    private func block(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(body)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The whole ratings dataset as selectable monospaced JSON, with copy in the
/// toolbar. Exists because selecting text inside a share-sheet preview in the
/// simulator is miserable; here one Copy tap puts it on the host clipboard.
private struct RatingsViewer: View {
    @State private var copied = false
    private let json = LabRatingStore.shared.jsonString()

    var body: some View {
        ScrollView {
            Text(json)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Ratings JSON")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(copied ? "Copied" : "Copy") {
                    Clipboard.copy(json)
                    copied = true
                }
            }
        }
    }
}

// MARK: - Pieces

private struct ReviewCardBody: View {
    let review: WeeklyReview
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(emphasizingNumbers(review.headline))
                .font(.title3.weight(.semibold))
            if let paragraph = review.paragraph, !paragraph.isEmpty {
                Text(emphasizingNumbers(paragraph))
            }
            if !review.changed.isEmpty {
                IconLines(icon: "arrow.up.arrow.down", title: "Changed",
                          tint: .orange, lines: review.changed)
            }
            if !review.steady.isEmpty {
                IconLines(icon: "equal", title: "Steady",
                          tint: .teal, lines: review.steady)
            }
            if !review.noticing.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "eye")
                        .font(.caption).foregroundStyle(.indigo)
                    Text(emphasizingNumbers(review.noticing)).italic()
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A tinted marker + label, then the lines with their numbers popped bold.
private struct IconLines: View {
    let icon: String
    let title: String
    let tint: Color
    let lines: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title.uppercased(), systemImage: icon)
                .font(.caption2.weight(.semibold)).foregroundStyle(tint)
            ForEach(lines, id: \.self) {
                Text(emphasizingNumbers($0)).font(.subheadline)
            }
        }
    }
}

// emphasizingNumbers moved to DesignSystem/NumberEmphasis.swift (0045) so the
// wrapped cards and the lab share one implementation.

/// The digest behind the run, humanized: one chip per app (symbol, reaches,
/// trend arrow parsed from the pre-formatted comparison) and the hour-of-day
/// shape of the week. Everything here is fixture data, so it is also the
/// reference sheet for scoring Grounded.
private struct WeekStrip: View {
    let digest: WeeklyDigest

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(digest.apps, id: \.app) { AppChip(app: $0) }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Sparkline(values: digest.hourHistogram, height: 26, tint: .secondary)
                HStack {
                    Text("12am"); Spacer(); Text("noon"); Spacer(); Text("11pm")
                }
                .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AppChip: View {
    let app: WeeklyDigest.AppWeek

    /// Known apps get their SchemeRegistry symbol; anything else a generic tile.
    private var symbol: String {
        SchemeRegistry.known
            .first { $0.name.caseInsensitiveCompare(app.app) == .orderedSame }?
            .symbol ?? "square.grid.2x2"
    }

    /// Parsed from the pre-formatted comparison, the same string the model
    /// sees, so the chip can never disagree with the digest.
    private var trend: (name: String, color: Color)? {
        guard let comparison = app.comparison else { return nil }
        if comparison.contains("up from") { return ("arrow.up.right", .orange) }
        if comparison.contains("down from") { return ("arrow.down.right", .teal) }
        return ("equal", .secondary)
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.caption)
            Text(app.app).font(.caption.weight(.medium))
            Text("\(app.reaches)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if let trend {
                Image(systemName: trend.name).font(.caption2).foregroundStyle(trend.color)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.fill.tertiary, in: Capsule())
    }
}

private struct LintBadge: View {
    let verdict: ReviewLint.Verdict

    private var problems: [String] {
        var out: [String] = []
        if verdict.emDash { out.append("em dash") }
        if let p = verdict.bannedPhrase { out.append("says \"\(p)\"") }
        if verdict.overLong { out.append("over \(ReviewLint.maxWords) words") }
        if !verdict.strayNumbers.isEmpty {
            out.append("stray numbers: \(verdict.strayNumbers.joined(separator: ", "))")
        }
        // 0045 — the deck checks.
        if !verdict.overLongSlots.isEmpty {
            out.append("overlong slots: \(verdict.overLongSlots.joined(separator: ", "))")
        }
        if let w = verdict.shameWord { out.append("shame word \"\(w)\"") }
        return out
    }

    var body: some View {
        Label(problems.joined(separator: ", "), systemImage: "exclamationmark.triangle")
            .font(.caption).foregroundStyle(.orange)
    }
}

private struct AxisPicker: View {
    let label: String
    @Binding var value: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Picker(label, selection: $value) {
                Text("–").tag(0)
                ForEach(1...5, id: \.self) { Text(String($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}
#endif

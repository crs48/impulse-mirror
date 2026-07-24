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
    @State private var allowReasoning = false
    @State private var paragraphMode = false
    // 0045 — deck mode: compose the card manifest, ask for slot copy, lint
    // per slot, and offer the real carousel rendering of every result.
    @State private var deckMode = true
    // 0041 — the layer A/B: strip a layer before rendering to measure whether
    // it earns its tokens (digest-only vs +log vs +reflections).
    @State private var includeReachLog = true
    @State private var includeReflections = true

    // Run
    private enum Phase { case setup, running, rating, revealed }
    @State private var phase = Phase.setup
    @State private var cards: [LabCard] = []
    @State private var ratingIndex = 0
    @State private var runNote: String?
    /// The digest behind the current run, for the week-at-a-glance strip.
    @State private var runDigest: WeeklyDigest?

    var body: some View {
        Form {
            switch phase {
            case .setup: setupSections
            case .running: ProgressView("Asking \(selectedModels.count) models…")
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
                    ForEach(DigestFixtures.names, id: \.self) { Text($0).tag($0) }
                }
            }
            Toggle("Include reach log", isOn: $includeReachLog)
            Toggle("Include reflections", isOn: $includeReflections)
        } header: { Text(useRealWeek ? "Source: your last 7 days" : "Fixture") } footer: {
            if let note = runNote { Text(note) }
            else if useRealWeek {
                Text("Real counts, log and reflection transcripts from this device, through the selection policy. Findings stay empty until the insight engine lands. Sensitive apps and turns are excluded.")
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

    // MARK: - Rating (blind)

    @ViewBuilder private var ratingSections: some View {
        if let digest = runDigest {
            // The week the reviews describe, at a glance. Doubles as the
            // grounding reference while scoring the Grounded axis.
            Section("The week") { WeekStrip(digest: digest) }
        }
        if ratingIndex < cards.count {
            let card = cards[ratingIndex]
            Section("Review \(ratingIndex + 1) of \(cards.count)") {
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
                Section("Rate it") {
                    AxisPicker(label: "Grounded", value: bind(\.grounded))
                    AxisPicker(label: "Tone", value: bind(\.tone))
                    AxisPicker(label: "Specific", value: bind(\.specific))
                    AxisPicker(label: "Fresh", value: bind(\.fresh))
                    AxisPicker(label: "Human", value: bind(\.human))
                }
            }
            Section {
                // Skim mode lives in the toolbar (top right): Skip advances
                // without scores, and a skipped card is simply not persisted,
                // so the ratings dataset never carries zeros.
                Button(ratingIndex == cards.count - 1 ? "Finish and reveal" : "Next review") {
                    advance()
                }
                .disabled(card.error == nil && !card.scores.complete)
            }
        }
    }

    // MARK: - Revealed

    @ViewBuilder private var revealedSections: some View {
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
        Section {
            Button("New run") { phase = .setup; cards = []; runNote = nil }
        }
        ratingsFooter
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
    @MainActor
    private func currentDigest() -> WeeklyDigest? {
        var loaded = useRealWeek
            ? RealWeekDigest.build(ctx: AppDatabase.shared.context)
            : try? DigestFixtures.load(fixtureName)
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

    private func advance() {
        if ratingIndex < cards.count - 1 { ratingIndex += 1; return }
        // All seen: persist the rated and the failed, then reveal names.
        // Skipped cards (no scores, no error) stay out of the dataset.
        let layers = [includeReachLog ? "log" : nil,
                      includeReflections ? "reflections" : nil]
            .compactMap(\.self).joined(separator: "+")
        let rows = cards.filter { $0.error != nil || $0.scores.complete }.map { card in
            LabRating(fixture: useRealWeek ? "real-week" : fixtureName, model: card.source,
                      promptVersion: promptVersion, temperature: temperature,
                      paragraphMode: paragraphMode,
                      grounded: card.scores.grounded, tone: card.scores.tone,
                      specific: card.scores.specific, fresh: card.scores.fresh,
                      human: card.scores.human, lintPassed: card.lint.passed,
                      inputTokens: card.inputTokens, outputTokens: card.outputTokens,
                      costUSD: card.costUSD, latencyMs: card.latencyMs, ratedAt: Date(),
                      error: card.error,
                      layers: layers.isEmpty ? "numbers" : layers)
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
    let costUSD: Double
    let latencyMs: Int
    let costWasReported: Bool
    var error: String? = nil
    var scores = Scores()

    var metricsLine: String {
        if error != nil { return "no response" }
        return source == "template"
            ? "deterministic, free, offline"
            : String(format: "%d in / %d out tokens · $%.5f%@ · %dms",
                     inputTokens, outputTokens, costUSD,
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

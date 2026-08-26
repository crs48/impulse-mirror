import Foundation

/// The picker's app list (0082 screens 1a/1b): which apps a study can watch,
/// which of them are featured, and how a chosen app resolves to the pack its
/// study runs under.
///
/// Membership is the intersection of two curated lists, neither owned here:
/// `SchemeRegistry` says which apps the app can intercept at all, and the
/// pack families (D5's seven) say which of them a study knows how to read.
/// A registry category with no family — music, news, shopping, finance… —
/// is deliberately absent from the funnel: promising a study we have no pack
/// for is the failure order 1b exists to prevent.
///
/// **Curation is pack data, not code** (0082 finding 6): the featured set is
/// the overlays that declare `featured: true`. What IS code is the featured
/// row's display order — the design's 1a ordering — because the frozen pack
/// schema carries no rank field and a contract amendment for a sort key is
/// not this package's call (flagged in the WP8 report). A featured overlay
/// the order list does not know is appended alphabetically, never dropped.
struct StudyCatalog {

    /// One pickable app: the registry entry plus its resolved pack identity.
    struct App: Identifiable, Equatable {
        let entry: SchemeRegistry.Entry
        let family: StudyFamily
        /// The overlay id (`instagram`) or the explicit family-default id
        /// (`social_feed_default`) — exactly what `Study.packId` stores and
        /// `StudyPackLibrary.resolvePack` answers.
        let packId: String
        let featured: Bool

        var id: String { entry.id }
        var name: String { entry.name }
    }

    /// A confirmed choice: the app plus its fully resolved pack — the demo's
    /// prompt (D1 wording, noun-filled) and the baseline's three questions
    /// come from here, never from hardcoded strings.
    struct Choice: Equatable {
        let app: App
        let pack: StudyPack

        var appName: String { app.name }
        var packId: String { app.packId }
        /// The pack's questions in the survey component's vocabulary (WP6's
        /// `BaselineQuestion` is a distinct type from the pack file's — the
        /// survey is deliberately pack-blind and takes data).
        var baselineQuestions: [BaselineQuestion] {
            pack.baselineQuestions.map { BaselineQuestion(id: $0.id, text: $0.text) }
        }
    }

    let apps: [App]

    /// The featured six (or however many the packs declare), in the design's
    /// 1a order.
    var featured: [App] {
        apps.filter(\.featured).sorted { a, b in
            let ia = Self.featuredDesignOrder.firstIndex(of: a.packId)
            let ib = Self.featuredDesignOrder.firstIndex(of: b.packId)
            switch (ia, ib) {
            case let (.some(x), .some(y)): return x < y
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): return a.name < b.name
            }
        }
    }

    /// "See all N supported apps" — the N is this, live, never a literal.
    var count: Int { apps.count }

    /// The sheet's sections: registry-category order, only categories with
    /// members. The section titles are the registry's own
    /// (`Category.title`), so a catalog rename reaches this screen too.
    var sections: [(category: SchemeRegistry.Category, apps: [App])] {
        SchemeRegistry.Category.allCases.compactMap { category in
            let members = apps.filter { $0.entry.category == category }
            return members.isEmpty ? nil : (category, members)
        }
    }

    func matches(_ query: String) -> [App] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return apps }
        return apps.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    func app(named name: String) -> App? {
        apps.first { $0.name == name }
    }

    // MARK: - Building

    /// The design's 1a ordering (0082 screen table): Instagram, Reddit, X,
    /// YouTube, TikTok, Hinge. Order only — membership comes from the packs.
    static let featuredDesignOrder = ["instagram", "reddit", "x", "youtube",
                                      "tiktok", "hinge"]

    /// Registry category → pack family (0082 finding 6's assignments). Nil
    /// means "no family, not in the funnel".
    static func family(for category: SchemeRegistry.Category) -> StudyFamily? {
        switch category {
        case .social:    return .socialFeed
        case .video:     return .video
        case .dating:    return .dating
        case .ai:        return .llm
        case .messaging: return .messaging
        case .mail:      return .email
        case .games:     return .games
        default:         return nil
        }
    }

    /// The overlay id an entry would carry: lowercased, alphanumerics only —
    /// "X" → `x`, "iMessage" → `imessage`, "ChatGPT" → `chatgpt`, "Prime
    /// Video" → `primevideo` (which has no overlay and rides the family
    /// default, as intended).
    static func overlayId(for name: String) -> String {
        String(name.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }).lowercased()
    }

    /// Build the catalog from the registry and one pack library. ~15 small
    /// JSON reads (the overlays), once per funnel entry; callers cache the
    /// result in view state.
    ///
    /// An overlay may re-house an app under a family its registry category
    /// does not map to (its `family` field is authoritative — `resolve.ts`
    /// throws on a mismatch, so trusting it here is what keeps the two
    /// resolvers agreeing). An entry with neither a family mapping nor an
    /// overlay is simply not in the catalog.
    static func load(library: StudyPackLibrary? = .bundled) -> StudyCatalog {
        let apps: [App] = SchemeRegistry.known.compactMap { entry in
            let overlay = library?.overlayFile(overlayId(for: entry.name))
            let family = overlay.flatMap { StudyFamily(rawValue: $0.family) }
                ?? Self.family(for: entry.category)
            guard let family else { return nil }
            return App(entry: entry,
                       family: family,
                       packId: overlay?.id ?? "\(family.rawValue)_default",
                       featured: overlay?.featured ?? false)
        }
        return StudyCatalog(apps: apps)
    }

    /// Resolve an app to its full pack. Nil only when the pack files are
    /// missing or invalid — an authoring failure the validator should have
    /// caught, so the caller recovers (back to the picker) rather than traps.
    func choice(for app: App, library: StudyPackLibrary? = .bundled) -> Choice? {
        guard let library,
              let pack = try? library.resolvePack(id: app.packId, appName: app.name)
        else { return nil }
        return Choice(app: app, pack: pack)
    }

    /// The resume path: `OnboardingProgress.chosenAppName` back to a choice.
    func choice(named name: String,
                library: StudyPackLibrary? = .bundled) -> Choice? {
        app(named: name).flatMap { choice(for: $0, library: library) }
    }
}

#if DEBUG
extension StudyCatalog.Choice {
    /// Previews' Instagram: the real bundled pack when the resources are
    /// there, a synthetic one otherwise, so every funnel screen previews
    /// even in a stripped host.
    static func previewInstagram() -> StudyCatalog.Choice {
        let catalog = StudyCatalog.load()
        if let app = catalog.app(named: "Instagram"),
           let choice = catalog.choice(for: app) {
            return choice
        }
        let entry = SchemeRegistry.known.first { $0.name == "Instagram" }
            ?? SchemeRegistry.known[0]
        let app = StudyCatalog.App(entry: entry, family: .socialFeed,
                                   packId: "instagram", featured: true)
        let pack = StudyPack(
            packId: "instagram", family: .socialFeed, label: "Social feeds",
            noun: StudyPack.Noun(app: "Instagram", open: "open",
                                 session: "scroll", feed: "feed"),
            pickerSubtitle: "your Instagram habit",
            prompt: "What sensation or thought brought you to Instagram right now?",
            baselineQuestions: [
                .init(id: "close_feeling",
                      text: "When you close Instagram, how do you usually feel?"),
                .init(id: "hoping_to_find",
                      text: "What do you go there hoping to find: people, escape, inspiration, something else?"),
                .init(id: "one_change",
                      text: "If this week changed one thing about you and Instagram, what would you want it to be?"),
            ],
            taxonomyExtra: [], frameLine: nil, featured: true,
            source: .overlay, sharperQuestions: [:])
        return StudyCatalog.Choice(app: app, pack: pack)
    }
}
#endif

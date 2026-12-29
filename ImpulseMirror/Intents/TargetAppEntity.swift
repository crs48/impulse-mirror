import AppIntents

/// The Shortcuts-facing representation of a target app. Users bind one of these
/// to the "Reflect Before Opening" action inside their per-app automation (0001).
///
/// **The id is a frozen catalog key, not the database UUID (0091).** A binding
/// stores "instagram" (`SchemeRegistry.Entry.key`), so it means the *app*, not a
/// row in one install's store — automations survive resets, reinstalls, and
/// migrations, and the store's UUIDs stay private.
///
/// A mirror the catalog does not list has no key and uses its row's UUID string:
/// one a person named themself (0094), or a custom target from before 0059.
/// Identifiers from pre-0091 automations are UUID strings too, and all of them
/// resolve through the same branch below. The cost is that a binding to a named
/// mirror does not survive a reinstall, because the row it names does not.
struct TargetAppEntity: AppEntity, Identifiable {
    let id: String
    var displayName: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Target App"

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(displayName)")
    }

    static var defaultQuery = TargetAppQuery()

    /// The canonical wire id for a stored target: its frozen catalog key, or the
    /// UUID string for a mirror the catalog does not list.
    init(_ target: Target) {
        self.id = target.catalogKey ?? target.id.uuidString
        self.displayName = target.displayName
    }

    init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

/// Resolves target entities for Shortcuts from the shared store (and, for catalog
/// keys nothing tracks yet, from the registry — resolution never creates rows;
/// `ReflectBeforeOpeningIntent.perform()` does, on first fire).
struct TargetAppQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [TargetAppEntity] {
        // One fetch for the whole batch; the dispatch itself lives in
        // `TargetStore.target(entityId:among:)` so the picker and the intents
        // can never disagree about what a binding names. Store rows resolve
        // under the *requested* id, so a pre-0091 UUID binding stays stable
        // instead of being half-rewritten to a catalog key.
        let rows = TargetStore.shared.all()
        return identifiers.compactMap { identifier in
            if let target = TargetStore.shared.target(entityId: identifier, among: rows) {
                return TargetAppEntity(id: identifier, displayName: target.displayName)
            }
            // A known catalog app with no row yet (fresh install, binding made
            // elsewhere): display-only — perform() creates the row when it fires.
            return SchemeRegistry.entry(forKey: identifier)
                .map { TargetAppEntity(id: identifier, displayName: $0.name) }
        }
    }

    /// Populates the App-field picker on the "Reflect Before Opening" action (0031)
    /// with only the apps the user tracks, so setting the action's app is a quick pick.
    @MainActor
    func suggestedEntities() async throws -> [TargetAppEntity] {
        TargetStore.shared.tracked().map(TargetAppEntity.init)
    }
}

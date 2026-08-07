import AppIntents

/// The Shortcuts-facing representation of a target app. Users bind one of these
/// to the "Reflect Before Opening" action inside their per-app automation (0001).
///
/// **The id is a frozen catalog key, not the database UUID (0068).** A binding
/// stores "instagram" (`SchemeRegistry.Entry.key`), so it means the *app*, not a
/// row in one install's store — automations survive resets, reinstalls, and
/// migrations, and the store's UUIDs stay private. Grandfathered pre-0059 custom
/// targets have no catalog key and use their UUID string instead; identifiers
/// from pre-0068 automations are UUID strings too, and both resolve through the
/// same legacy branch below.
struct TargetAppEntity: AppEntity, Identifiable {
    let id: String
    var displayName: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Target App"

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(displayName)")
    }

    static var defaultQuery = TargetAppQuery()

    /// The canonical wire id for a stored target: its frozen catalog key, or the
    /// UUID string for grandfathered customs.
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
        identifiers.compactMap { identifier in
            // Legacy branch: pre-0068 automations and grandfathered customs bind
            // UUID strings. Resolve under the *requested* id, so an old binding
            // stays stable instead of being half-rewritten to a catalog key.
            if let uuid = UUID(uuidString: identifier) {
                return TargetStore.shared.target(id: uuid)
                    .map { TargetAppEntity(id: identifier, displayName: $0.displayName) }
            }
            if let target = TargetStore.shared.target(catalogKey: identifier) {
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

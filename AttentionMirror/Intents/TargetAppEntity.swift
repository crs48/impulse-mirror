import AppIntents

/// The Shortcuts-facing representation of a target app. Users bind one of these
/// to the "Reflect Before Opening" action inside their per-app automation (0001).
struct TargetAppEntity: AppEntity, Identifiable {
    let id: UUID
    var displayName: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Target App"

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(displayName)")
    }

    static var defaultQuery = TargetAppQuery()
}

/// Resolves target entities for Shortcuts from the shared store.
struct TargetAppQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [TargetAppEntity] {
        TargetStore.shared.all()
            .filter { identifiers.contains($0.id) }
            .map { TargetAppEntity(id: $0.id, displayName: $0.displayName) }
    }

    /// Populates the App-field picker on the "Reflect Before Opening" action (0024)
    /// with only the apps the user tracks, so setting the action's app is a quick pick.
    @MainActor
    func suggestedEntities() async throws -> [TargetAppEntity] {
        TargetStore.shared.tracked().map { TargetAppEntity(id: $0.id, displayName: $0.displayName) }
    }
}

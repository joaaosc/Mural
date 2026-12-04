import AppIntents
import MuralKit

nonisolated struct BoardEntity: IndexedEntity, Equatable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mural"
    static let defaultQuery = BoardEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct BoardEntityQuery: EntityStringQuery {
    @AppDependency private var library: BoardLibrary

    init() {}

    init(library: BoardLibrary) {
        self.library = library
    }

    func entries() async throws -> [BoardLibraryEntry] {
        try await library.listReport().entries.filter { $0.manifest.cloud?.database != .shared }
    }

    func suggestedEntities() async throws -> [BoardEntity] {
        try await entries().map { BoardEntity(id: $0.manifest.id.rawValue, name: $0.manifest.name) }
    }

    func entities(for identifiers: [UUID]) async throws -> [BoardEntity] {
        let wanted = Set(identifiers)
        return try await suggestedEntities().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [BoardEntity] {
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await suggestedEntities().filter { text.isEmpty || $0.name.localizedStandardContains(text) }
    }
}

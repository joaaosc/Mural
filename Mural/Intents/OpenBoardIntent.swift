import AppIntents
import MuralKit

struct OpenBoardIntent: OpenIntent {
    static let title: LocalizedStringResource = "Abrir Mural"
    static let description = IntentDescription("Abre um mural da biblioteca do Buvard.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Mural") var target: BoardEntity
    @AppDependency private var tabs: MuralTabs
    @AppDependency private var library: BoardLibrary

    static var parameterSummary: some ParameterSummary {
        Summary("Abrir \(\.$target)")
    }

    init() {}

    init(tabs: MuralTabs, library: BoardLibrary) {
        self.tabs = tabs
        self.library = library
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let entry = try await BoardEntityQuery(library: library).entries().first(where: { $0.manifest.id.rawValue == target.id })
        else {
            throw BoardLibraryError.unavailableRoute(.saved(BoardID(target.id)))
        }
        tabs.open(entry.route, title: entry.manifest.name)
        tabs.showWindow()
        return .result()
    }
}

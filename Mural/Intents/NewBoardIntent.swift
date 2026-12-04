import AppIntents

struct NewBoardIntent: AppIntent {
    static let title: LocalizedStringResource = "Novo Mural"
    static let description = IntentDescription("Cria um mural na biblioteca do Buvard e abre sua janela.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Nome") var name: String
    @AppDependency private var tabs: MuralTabs

    static var parameterSummary: some ParameterSummary {
        Summary("Criar mural com o nome \(\.$name)")
    }

    init() {}

    init(tabs: MuralTabs) {
        self.tabs = tabs
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await tabs.waitForWindow()
        try await tabs.createBoard(named: name)
        return .result()
    }
}

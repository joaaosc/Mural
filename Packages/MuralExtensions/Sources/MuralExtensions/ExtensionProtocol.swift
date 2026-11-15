import Foundation

public enum ExtensionZone: String, Codable, Sendable, CaseIterable {
    case sidebar, menu, menubar
}

public enum ExtensionCapability: String, Codable, Sendable, CaseIterable {
    case selection, board, library
}

public struct ExtensionCommand: Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let symbol: String
    public let zones: [ExtensionZone]
    public let capabilities: [ExtensionCapability]

    public init(id: String, title: String, symbol: String, zones: [ExtensionZone], capabilities: [ExtensionCapability]) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.zones = zones
        self.capabilities = capabilities
    }
}

public struct WeightedWord: Codable, Sendable, Equatable {
    public let word: String
    public let weight: Int

    public init(word: String, weight: Int) {
        self.word = word
        self.weight = weight
    }
}

public struct ExtensionRequest: Codable, Sendable {
    public enum Action: String, Codable, Sendable { case commands, begin, append, finish, cancel }
    public let action: Action
    public let version: Int
    public let runID: UUID
    public let commandID: String?
    public let texts: [String]

    public init(action: Action, runID: UUID, commandID: String? = nil, texts: [String] = []) {
        self.action = action
        self.version = 1
        self.runID = runID
        self.commandID = commandID
        self.texts = texts
    }
}

public struct ExtensionResponse: Codable, Sendable {
    public let version: Int
    public let runID: UUID?
    public let commands: [ExtensionCommand]
    public let words: [WeightedWord]
    public let note: String?
    public let error: String?

    public init(
        runID: UUID? = nil, commands: [ExtensionCommand] = [], words: [WeightedWord] = [], note: String? = nil, error: String? = nil
    ) {
        self.version = 1
        self.runID = runID
        self.commands = commands
        self.words = words
        self.note = note
        self.error = error
    }
}

public enum ExtensionValidation {
    public static func commands(_ commands: [ExtensionCommand]) -> Bool {
        guard commands.count <= 32 else { return false }
        var ids = Set<String>()
        return commands.allSatisfy {
            !$0.id.isEmpty && $0.id.utf8.count <= 128 && ids.insert($0.id).inserted
                && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && $0.title.utf8.count <= 256 && isDisplayable($0.title)
                && $0.symbol.wholeMatch(of: /[a-z0-9.]{1,64}/) != nil
                // Sem repetição, zonas e capacidades ficam limitadas aos casos que existem.
                && !$0.zones.isEmpty && Set($0.zones).count == $0.zones.count
                && !$0.capabilities.isEmpty && Set($0.capabilities).count == $0.capabilities.count
        }
    }

    // Texto da extensão vai para menus, botões e avisos do app: quebra de linha ou caractere de controle desmontaria a linha, e
    // um caractere de formato (U+202E, que inverte a direção) faria o texto parecer outro.
    private static func isDisplayable(_ text: String) -> Bool {
        !text.unicodeScalars.contains {
            [.control, .format].contains($0.properties.generalCategory) || CharacterSet.newlines.contains($0)
        }
    }

    public static func message(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.count <= 1_024 && isDisplayable(text)
    }

    public static func words(_ words: [WeightedWord]) -> Bool {
        guard words.count <= 200 else { return false }
        var seen = Set<String>()
        return words.allSatisfy {
            !$0.word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && $0.word.utf8.count <= 256 && isDisplayable($0.word) && (1...1_000_000).contains($0.weight)
                && seen.insert($0.word).inserted
        }
    }
}

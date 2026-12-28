import Foundation

/// Estado navegacional persistível de um mural.
public struct BoardWorkspaceState: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var contentRevision: Int
    public var canvas: CanvasWorkspaceState
    public var path: [WorkspaceDestination]
    public var filter: WorkspaceFilter?
    public var readingPositions: [UUID: ReadingPosition]
    /// Estado dos parágrafos por nota (ou abertura de lista).
    public var openStretches: [UUID: OpenStretchMemory]
    /// Tema próprio deste mural (nome da paleta). `nil` segue o tema padrão do app. É texto, e não um tipo do app, para o
    /// pacote não depender das paletas: quem lê descarta o nome que não conhece.
    public var themePalette: String?
    /// Escolha por nota (ou abertura de lista): `true` permite dobrar, `false` mostra o texto inteiro. Quem não
    /// está aqui segue o ajuste global do app. É da visualização deste Mac, como o tema: não vai ao `.mural` nem ao iCloud.
    public var foldOverrides: [UUID: Bool]

    /// Maior nome de tema aceito na validação.
    public static let maximumThemePaletteLength = 32
    /// Teto de entradas aceitas em `openStretches` ao ler `view-state.json`.
    public static let maximumOpenStretchEntries = 4_096

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        contentRevision: Int = 0,
        canvas: CanvasWorkspaceState = CanvasWorkspaceState(),
        path: [WorkspaceDestination] = [],
        filter: WorkspaceFilter? = nil,
        readingPositions: [UUID: ReadingPosition] = [:],
        openStretches: [UUID: OpenStretchMemory] = [:],
        themePalette: String? = nil,
        foldOverrides: [UUID: Bool] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.contentRevision = contentRevision
        self.canvas = canvas
        self.path = path
        self.filter = filter
        self.readingPositions = readingPositions
        self.openStretches = openStretches
        self.themePalette = themePalette
        self.foldOverrides = foldOverrides
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, contentRevision, canvas, path, filter, readingPositions, openStretches, themePalette, foldOverrides
    }

    public static let `default` = BoardWorkspaceState()

    public var destinations: [WorkspaceDestination] {
        get { path }
        set { path = newValue }
    }
}

extension BoardWorkspaceState {
    /// Estados gravados antes de `openStretches`, `themePalette` e `foldOverrides` existirem abrem com a memória vazia, sem tema
    /// próprio e sem escolha de dobra por nota.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            contentRevision: try container.decode(Int.self, forKey: .contentRevision),
            canvas: try container.decode(CanvasWorkspaceState.self, forKey: .canvas),
            path: try container.decode([WorkspaceDestination].self, forKey: .path),
            filter: try container.decodeIfPresent(WorkspaceFilter.self, forKey: .filter),
            readingPositions: try container.decode([UUID: ReadingPosition].self, forKey: .readingPositions),
            // Recuperação isolada: um erro em `openStretches` descarta só as entradas inválidas sem mandar `view-state.json` para a quarentena.
            openStretches: Self.decodeOpenStretches(from: container),
            // `try?`: um tipo diferente vindo de uma versão futura vale como "sem tema próprio" e não derruba o estado inteiro.
            themePalette: (try? container.decodeIfPresent(String.self, forKey: .themePalette)) ?? nil,
            // `try?` pelo mesmo motivo: lixo nesta chave perde só as escolhas de dobra, e não manda o arquivo para a quarentena.
            foldOverrides: (try? container.decodeIfPresent([UUID: Bool].self, forKey: .foldOverrides)) ?? [:])
    }

    private static func decodeOpenStretches(from container: KeyedDecodingContainer<CodingKeys>) -> [UUID: OpenStretchMemory] {
        guard container.contains(.openStretches), (try? container.decodeNil(forKey: .openStretches)) != true else { return [:] }
        if var list = try? container.nestedUnkeyedContainer(forKey: .openStretches) {
            var result: [UUID: OpenStretchMemory] = [:]
            var pairsRead = 0
            while !list.isAtEnd, pairsRead < maximumOpenStretchEntries {
                pairsRead += 1
                let keyEntry = (try? list.decode(FailableWorkspaceEntry<UUID>.self)) ?? FailableWorkspaceEntry(value: nil)
                guard !list.isAtEnd else { break }
                let valueEntry =
                    (try? list.decode(FailableWorkspaceEntry<OpenStretchMemory>.self)) ?? FailableWorkspaceEntry(value: nil)
                if let id = keyEntry.value, let memory = valueEntry.value {
                    result[id] = memory
                }
            }
            return result
        }
        return (try? container.decode([UUID: OpenStretchMemory].self, forKey: .openStretches)) ?? [:]
    }
}

private struct FailableWorkspaceEntry<Value: Decodable>: Decodable {
    let value: Value?

    init(value: Value?) {
        self.value = value
    }

    init(from decoder: any Decoder) {
        value = try? Value(from: decoder)
    }
}

extension BoardWorkspaceState {
    /// Grava os dicionários no formato de sempre (lista plana chave, valor, chave, valor…), mas ordenados pelo id: a ordem de
    /// iteração de um `[UUID: …]` muda a cada execução, e a cópia do iCloud Drive compara bytes, então regravaria sem mudança real.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(contentRevision, forKey: .contentRevision)
        try container.encode(canvas, forKey: .canvas)
        try container.encode(path, forKey: .path)
        try container.encodeIfPresent(filter, forKey: .filter)
        try Self.encodeFlat(readingPositions, into: &container, forKey: .readingPositions)
        try Self.encodeFlat(openStretches, into: &container, forKey: .openStretches)
        // Só grava quando há tema próprio: os arquivos de quem nunca escolheu um não mudam de bytes.
        try container.encodeIfPresent(themePalette, forKey: .themePalette)
        // Idem para as escolhas de dobra. A build anterior ignora a chave que não conhece e lê o resto do arquivo.
        if !foldOverrides.isEmpty { try Self.encodeFlat(foldOverrides, into: &container, forKey: .foldOverrides) }
    }

    private static func encodeFlat<Value: Encodable>(
        _ dictionary: [UUID: Value], into container: inout KeyedEncodingContainer<CodingKeys>, forKey key: CodingKeys
    ) throws {
        var list = container.nestedUnkeyedContainer(forKey: key)
        for (id, value) in dictionary.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            try list.encode(id)
            try list.encode(value)
        }
    }
}

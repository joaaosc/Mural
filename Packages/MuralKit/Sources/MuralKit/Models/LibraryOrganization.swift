import Foundation

/// O ícone de uma pasta de murais: um símbolo do sistema (SF Symbol) ou um emoji. No JSON vira `{"symbol": "star.fill"}` ou
/// `{"emoji": "🎓"}`. Só existe valor válido: o arquivo é local, mas é entrada de disco, então a leitura também valida.
public enum BoardFolderIcon: Codable, Equatable, Sendable {
    case symbol(String)
    case emoji(String)

    /// Nome de SF Symbol: 1 a 64 caracteres de `a-z`, `0-9` e ponto.
    public init?(symbol name: String) {
        guard (1...64).contains(name.utf8.count),
            name.utf8.allSatisfy({ ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x2E })
        else { return nil }
        self = .symbol(name)
    }

    /// Exatamente um caractere que seja emoji. Dígito, `#` e `©` têm a propriedade "emoji" mas só valem como emoji com o
    /// seletor de variação (U+FE0F) ou na forma de emoji por padrão; o resto (letras, texto) não vale.
    public init?(emoji text: String) {
        guard text.count == 1, let first = text.unicodeScalars.first, text.unicodeScalars.count <= 16,
            first.properties.isEmoji,
            first.properties.isEmojiPresentation || text.unicodeScalars.contains(where: { $0.value == 0xFE0F })
        else { return nil }
        self = .emoji(text)
    }

    private enum CodingKeys: String, CodingKey { case symbol, emoji }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let name = try container.decodeIfPresent(String.self, forKey: .symbol), let icon = Self(symbol: name) {
            self = icon
        } else if let text = try container.decodeIfPresent(String.self, forKey: .emoji), let icon = Self(emoji: text) {
            self = icon
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Ícone inválido"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .symbol(let name): try container.encode(name, forKey: .symbol)
        case .emoji(let text): try container.encode(text, forKey: .emoji)
        }
    }
}

/// Pasta de murais da barra lateral. Não confundir com o cartão de pasta (`ItemKind.folder`), que fica dentro de um mural.
public struct BoardFolder: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    /// Mesma paleta das etiquetas de cartão: o app já sabe nomear e pintar cada cor. `nil` é "Automática": segue a cor de
    /// destaque do sistema, como as pastas do Finder.
    public var color: TagColor?
    /// `nil` é a pasta comum.
    public var icon: BoardFolderIcon?
    /// Ordem dos murais dentro da pasta.
    public var boardIDs: [BoardID]

    public init(
        id: UUID = UUID(), name: String, color: TagColor? = nil, icon: BoardFolderIcon? = nil, boardIDs: [BoardID] = []
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.icon = icon
        self.boardIDs = boardIDs
    }

    private enum CodingKeys: String, CodingKey { case id, name, color, automaticColor, icon, boardIDs }

    /// Igual ao `Codable` sintetizado, mas `color` e `icon` podem faltar (arquivos antigos, pasta automática ou sem ícone).
    /// Cor ou ícone ilegível (valor que esta versão não conhece) vira `nil` só naquela pasta: a organização não perde as
    /// pastas, favoritos e cores de etiqueta por causa de um enfeite.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        if (try? container.decodeIfPresent(Bool.self, forKey: .automaticColor)) == true {
            color = nil
        } else {
            color = (try? container.decodeIfPresent(TagColor.self, forKey: .color)) ?? nil
        }
        icon = (try? container.decodeIfPresent(BoardFolderIcon.self, forKey: .icon)) ?? nil
        boardIDs = try container.decode([BoardID].self, forKey: .boardIDs)
    }

    /// Grava SEMPRE `color`: a v2.0.5 publicada exige a chave (`keyNotFound` faria o app antigo mover o arquivo para
    /// `.corrupt` e gravar por cima). Pasta automática grava `"blue"` (o que o app antigo mostra) mais `automaticColor: true`,
    /// que manda na leitura. O app antigo ignora `icon` e `automaticColor`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(color ?? .blue, forKey: .color)
        if color == nil { try container.encode(true, forKey: .automaticColor) }
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encode(boardIDs, forKey: .boardIDs)
    }
}

/// A cor de uma etiqueta com nome (`BoardItem.tags`). Mora na organização da biblioteca, e não no cartão, porque o mesmo nome
/// aparece em vários cartões e murais e tem uma cor só, como as tags do Finder.
public struct TagColorAssignment: Codable, Equatable, Sendable {
    /// O nome como os cartões o guardam (`TagName.normalize`).
    public var name: String
    public var color: TagColor

    public init(name: String, color: TagColor) {
        self.name = name
        self.color = color
    }
}

/// Favoritos, pastas de murais e cores das etiquetas com nome. É só organização da barra lateral: mora num JSON local na raiz
/// da biblioteca, fora dos pacotes dos murais, e não vai na exportação nem no iCloud. Os tipos são valores e as mutações são
/// puras (devolvem a cópia nova), para as regras serem testadas sem disco.
///
/// Invariantes: `favorites` não repete id; um mural está em no máximo uma pasta; uma etiqueta tem no máximo uma cor. Listas, e
/// não dicionários por `BoardID` ou por nome, porque o `Codable` sintetizado de um dicionário com chave struct vira lista plana
/// sem ordem fixa.
public struct LibraryOrganization: Codable, Equatable, Sendable {
    /// Versão do formato do arquivo; o app recusa gravar por cima de uma versão maior que esta.
    public static let currentSchemaVersion = 1
    /// Nome de uma pasta criada ou renomeada sem texto.
    public static var untitledFolderName: String {
        String(
            localized: "Pasta sem nome", bundle: #bundle,
            comment: "Nome padrão de uma pasta de murais na barra lateral criada ou renomeada sem texto.")
    }

    public static let empty = LibraryOrganization()

    public var schemaVersion: Int
    /// Ordem de favoritação.
    public var favorites: [BoardID]
    public var folders: [BoardFolder]
    /// Seções da barra lateral recolhidas (identificadores definidos por quem desenha a barra).
    public var collapsedSections: [String]
    /// A cor de cada etiqueta com nome, no máximo uma entrada por nome (comparado por `TagName.key`). Etiqueta sem entrada fica
    /// sem cor. Como o resto deste arquivo, vale só neste Mac.
    public var tagColors: [TagColorAssignment]

    public init(
        schemaVersion: Int = LibraryOrganization.currentSchemaVersion, favorites: [BoardID] = [],
        folders: [BoardFolder] = [], collapsedSections: [String] = [], tagColors: [TagColorAssignment] = []
    ) {
        self.schemaVersion = schemaVersion
        self.favorites = favorites
        self.folders = folders
        self.collapsedSections = collapsedSections
        self.tagColors = tagColors
    }

    /// Igual ao `Codable` sintetizado, menos as cores das etiquetas, que podem faltar: um arquivo gravado antes delas continua
    /// lendo, sem precisar de outra versão do esquema.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        favorites = try container.decode([BoardID].self, forKey: .favorites)
        folders = try container.decode([BoardFolder].self, forKey: .folders)
        collapsedSections = try container.decode([String].self, forKey: .collapsedSections)
        tagColors = try container.decodeIfPresent([TagColorAssignment].self, forKey: .tagColors) ?? []
    }

    // MARK: Consulta

    public func isFavorite(_ board: BoardID) -> Bool { favorites.contains(board) }

    /// A pasta que guarda o mural; `nil` se ele está "sem pasta".
    public func folderID(of board: BoardID) -> UUID? {
        folders.first { $0.boardIDs.contains(board) }?.id
    }

    public func folder(withID id: UUID) -> BoardFolder? { folders.first { $0.id == id } }

    public func isCollapsed(_ section: String) -> Bool { collapsedSections.contains(section) }

    /// A cor da etiqueta, sem diferenciar maiúsculas, acentos e largura; `nil` se ela não tem cor. O nome entra como os cartões o
    /// guardam (`TagName.normalize`).
    public func tagColor(for name: String) -> TagColor? {
        let key = TagName.key(name)
        return tagColors.first { TagName.key($0.name) == key }?.color
    }

    /// Aparar espaços; sem texto sobra o nome padrão.
    public static func normalizedFolderName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? untitledFolderName : trimmed
    }

    // MARK: Mutações puras

    public func settingFavorite(_ board: BoardID, _ isFavorite: Bool) -> LibraryOrganization {
        var copy = self
        if isFavorite {
            if !copy.favorites.contains(board) { copy.favorites.append(board) }
        } else {
            copy.favorites.removeAll { $0 == board }
        }
        return copy
    }

    /// Cria a pasta no fim da lista e devolve também a pasta criada (o id é novo).
    public func addingFolder(
        named name: String, color: TagColor? = nil, icon: BoardFolderIcon? = nil
    ) -> (LibraryOrganization, BoardFolder) {
        let folder = BoardFolder(name: Self.normalizedFolderName(name), color: color, icon: icon)
        var copy = self
        copy.folders.append(folder)
        return (copy, folder)
    }

    public func renamingFolder(_ id: UUID, to name: String) -> LibraryOrganization {
        updatingFolder(id) { $0.name = Self.normalizedFolderName(name) }
    }

    /// `nil` volta a pasta para "Automática".
    public func recoloringFolder(_ id: UUID, to color: TagColor?) -> LibraryOrganization {
        updatingFolder(id) { $0.color = color }
    }

    /// Nome, cor e ícone de uma vez, para a folha de edição gravar uma única mudança.
    public func editingFolder(_ id: UUID, name: String, color: TagColor?, icon: BoardFolderIcon?) -> LibraryOrganization {
        updatingFolder(id) {
            $0.name = Self.normalizedFolderName(name)
            $0.color = color
            $0.icon = icon
        }
    }

    /// O identificador da seção de uma pasta em `collapsedSections`.
    public static func sectionID(forFolder id: UUID) -> String { "folder:\(id.uuidString)" }

    /// Os murais da pasta voltam a "sem pasta"; os favoritos não mudam. O recolhimento da seção da pasta também sai da lista, para
    /// ela não ficar guardada para sempre.
    public func deletingFolder(_ id: UUID) -> LibraryOrganization {
        var copy = self
        copy.folders.removeAll { $0.id == id }
        let section = Self.sectionID(forFolder: id)
        copy.collapsedSections.removeAll { $0 == section }
        return copy
    }

    /// Tira o mural da pasta anterior e o põe no fim da nova. `nil` o deixa "sem pasta". Pasta inexistente também
    /// tira o mural da anterior e o deixa sem pasta, para nunca perder o mural nem duplicá-lo.
    public func moving(_ board: BoardID, to folderID: UUID?) -> LibraryOrganization {
        var copy = self
        for index in copy.folders.indices { copy.folders[index].boardIDs.removeAll { $0 == board } }
        if let folderID, let index = copy.folders.firstIndex(where: { $0.id == folderID }) {
            copy.folders[index].boardIDs.append(board)
        }
        return copy
    }

    public func settingSection(_ section: String, collapsed: Bool) -> LibraryOrganization {
        var copy = self
        if collapsed {
            if !copy.collapsedSections.contains(section) { copy.collapsedSections.append(section) }
        } else {
            copy.collapsedSections.removeAll { $0 == section }
        }
        return copy
    }

    /// Dá a cor à etiqueta; `nil` tira a cor. O nome é normalizado como nos cartões, e um nome que fica vazio não muda nada. A
    /// troca de cor fica no lugar da entrada antiga, com a grafia nova, para o arquivo não mudar de ordem a cada troca.
    public func settingTagColor(_ color: TagColor?, for name: String) -> LibraryOrganization {
        guard let name = TagName.normalize([name]).first else { return self }
        let key = TagName.key(name)
        var copy = self
        let index = copy.tagColors.firstIndex { TagName.key($0.name) == key }
        switch (color, index) {
        case (let color?, let index?): copy.tagColors[index] = TagColorAssignment(name: name, color: color)
        case (let color?, nil): copy.tagColors.append(TagColorAssignment(name: name, color: color))
        case (nil, _): copy.tagColors.removeAll { TagName.key($0.name) == key }
        }
        return copy
    }

    /// Remove os murais que não existem mais. Pastas vazias continuam: a pessoa as criou.
    public func pruned(keeping alive: Set<BoardID>) -> LibraryOrganization {
        var copy = self
        copy.favorites.removeAll { !alive.contains($0) }
        for index in copy.folders.indices { copy.folders[index].boardIDs.removeAll { !alive.contains($0) } }
        return copy
    }

    private func updatingFolder(_ id: UUID, _ change: (inout BoardFolder) -> Void) -> LibraryOrganization {
        var copy = self
        guard let index = copy.folders.firstIndex(where: { $0.id == id }) else { return self }
        change(&copy.folders[index])
        return copy
    }
}

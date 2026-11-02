import Foundation

/// Pasta de murais da barra lateral. Não confundir com o cartão de pasta (`ItemKind.folder`), que fica dentro de um mural.
public struct BoardFolder: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    /// Mesma paleta das etiquetas de cartão: o app já sabe nomear e pintar cada cor.
    public var color: TagColor
    /// Ordem dos murais dentro da pasta.
    public var boardIDs: [BoardID]

    public init(id: UUID = UUID(), name: String, color: TagColor, boardIDs: [BoardID] = []) {
        self.id = id
        self.name = name
        self.color = color
        self.boardIDs = boardIDs
    }
}

/// Favoritos e pastas de murais. É só organização da barra lateral: mora num JSON local na raiz da biblioteca, fora dos
/// pacotes dos murais, e não vai na exportação nem no iCloud. Os tipos são valores e as mutações são puras (devolvem a cópia
/// nova), para as regras serem testadas sem disco.
///
/// Invariantes: `favorites` não repete id; um mural está em no máximo uma pasta. Listas, e não dicionários por `BoardID`,
/// porque o `Codable` sintetizado de um dicionário com chave struct vira lista plana sem ordem fixa.
public struct LibraryOrganization: Codable, Equatable, Sendable {
    /// Versão do formato do arquivo; o app recusa gravar por cima de uma versão maior que esta.
    public static let currentSchemaVersion = 1
    /// Nome de uma pasta criada ou renomeada sem texto.
    public static let untitledFolderName = "Pasta sem nome"

    public static let empty = LibraryOrganization()

    public var schemaVersion: Int
    /// Ordem de favoritação.
    public var favorites: [BoardID]
    public var folders: [BoardFolder]
    /// Seções da barra lateral recolhidas (identificadores definidos por quem desenha a barra).
    public var collapsedSections: [String]

    public init(
        schemaVersion: Int = LibraryOrganization.currentSchemaVersion, favorites: [BoardID] = [],
        folders: [BoardFolder] = [], collapsedSections: [String] = []
    ) {
        self.schemaVersion = schemaVersion
        self.favorites = favorites
        self.folders = folders
        self.collapsedSections = collapsedSections
    }

    // MARK: Consulta

    public func isFavorite(_ board: BoardID) -> Bool { favorites.contains(board) }

    /// A pasta que guarda o mural; `nil` se ele está "sem pasta".
    public func folderID(of board: BoardID) -> UUID? {
        folders.first { $0.boardIDs.contains(board) }?.id
    }

    public func folder(withID id: UUID) -> BoardFolder? { folders.first { $0.id == id } }

    public func isCollapsed(_ section: String) -> Bool { collapsedSections.contains(section) }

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
    public func addingFolder(named name: String, color: TagColor) -> (LibraryOrganization, BoardFolder) {
        let folder = BoardFolder(name: Self.normalizedFolderName(name), color: color)
        var copy = self
        copy.folders.append(folder)
        return (copy, folder)
    }

    public func renamingFolder(_ id: UUID, to name: String) -> LibraryOrganization {
        updatingFolder(id) { $0.name = Self.normalizedFolderName(name) }
    }

    public func recoloringFolder(_ id: UUID, to color: TagColor) -> LibraryOrganization {
        updatingFolder(id) { $0.color = color }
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

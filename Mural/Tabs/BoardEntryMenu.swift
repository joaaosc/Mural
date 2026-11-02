import CoreTransferable
import MuralKit
import SwiftUI

/// O menu de contexto de um mural, igual na barra lateral e na galeria: abrir, favoritar, mover para uma pasta de murais e as
/// ações destrutivas no fim, separadas.
struct BoardEntryMenu: View {
    let entry: BoardLibraryEntry
    /// O papel da pessoa no mural do iCloud (`MuralTabs.role(for:)`): `nil` num mural só deste Mac.
    let role: BoardCloudInfo.Database?
    /// Favoritos e pastas; `nil` nos testes e nas prévias que não têm o índice.
    let organization: LibraryOrganizationModel?
    var onOpen: () -> Void
    var onDelete: () -> Void
    var onRemoveFromICloud: () -> Void

    var body: some View {
        Button("Abrir", action: onOpen)
        if let organization, organization.isLoaded, !organization.isReadOnly {
            let boardID = entry.manifest.id
            let isFavorite = organization.isFavorite(boardID)
            Button(isFavorite ? "Desfavoritar" : "Favoritar") {
                Task { await organization.setFavorite(boardID, !isFavorite) }
            }
            let current = organization.folder(of: boardID)?.id
            Menu("Mover para") {
                ForEach(organization.organization.folders) { folder in
                    // Um `Toggle` mostra a marca na pasta atual, como o menu Etiquetas do Finder.
                    Toggle(
                        folder.name,
                        isOn: Binding(
                            get: { current == folder.id },
                            set: { isOn in Task { await organization.move(board: boardID, to: isOn ? folder.id : nil) } }))
                }
                if !organization.organization.folders.isEmpty { Divider() }
                Toggle(
                    "Nenhuma pasta",
                    isOn: Binding(
                        get: { current == nil },
                        set: { isOn in if isOn { Task { await organization.move(board: boardID, to: nil) } } }))
            }
            .accessibilityIdentifier("board-menu-move")
        }
        Divider()
        if role == .private {
            Button("Tirar do iCloud…", action: onRemoveFromICloud)
        }
        Button(deleteTitle, role: .destructive, action: onDelete)
            .accessibilityIdentifier("sidebar-delete-board")
    }

    private var deleteTitle: String {
        entry.route.isDraft ? "Descartar Rascunho…" : BoardDeletionRequest.menuTitle(role: role)
    }
}

/// O que viaja ao arrastar a linha de um mural até o cabeçalho de uma pasta de murais: só o id.
///
/// Vai como texto (`mural-board:<uuid>`), e não como um tipo próprio, porque um tipo próprio exigiria declarar um UTType no
/// Info.plist só para um arrasto que nunca sai do app. O prefixo faz o cabeçalho recusar qualquer outro texto solto nele.
nonisolated struct BoardDragToken: Transferable, Equatable, Sendable {
    static let prefix = "mural-board:"

    let boardID: BoardID

    var text: String { Self.prefix + boardID.rawValue.uuidString }

    init(boardID: BoardID) {
        self.boardID = boardID
    }

    /// - Returns: `nil` se o texto não veio de uma linha de mural.
    init?(text: String) {
        guard text.hasPrefix(Self.prefix), let uuid = UUID(uuidString: String(text.dropFirst(Self.prefix.count))) else {
            return nil
        }
        boardID = BoardID(rawValue: uuid)
    }

    enum DecodingError: Error {
        case notABoard
    }

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.text) { text in
            guard let token = BoardDragToken(text: text) else { throw DecodingError.notABoard }
            return token
        }
    }
}

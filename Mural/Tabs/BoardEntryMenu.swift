import CoreTransferable
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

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
    /// "Mover para ▸ Nova Pasta…": quem mostra o menu abre a folha de nome (`newFolderSheet`); um menu não hospeda folhas.
    var onNewFolder: () -> Void = {}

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
                Button("Nova Pasta…", action: onNewFolder)
                    .accessibilityIdentifier("board-menu-new-folder")
                Divider()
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

extension View {
    /// A folha de nome de "Mover para ▸ Nova Pasta…": cria a pasta com a próxima cor livre da paleta, move o mural para ela e a
    /// deixa aberta na barra lateral.
    func newFolderSheet(isPresented: Binding<Bool>, boardID: BoardID, organization: LibraryOrganizationModel?) -> some View {
        modifier(NewFolderForBoardSheet(isPresented: isPresented, boardID: boardID, organization: organization))
    }
}

private struct NewFolderForBoardSheet: ViewModifier {
    @Binding var isPresented: Bool
    let boardID: BoardID
    let organization: LibraryOrganizationModel?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented) {
                NameSheet(
                    title: "Nova pasta de murais", placeholder: "Nome da pasta", text: $name, actionTitle: "Criar e Mover",
                    onCancel: { isPresented = false },
                    onConfirm: {
                        isPresented = false
                        let folderName = name
                        name = ""
                        guard let organization else { return }
                        Task {
                            let color = LibraryOrganizationModel.nextFolderColor(after: organization.organization.folders)
                            let folder = await organization.createFolder(named: folderName, color: color)
                            await organization.move(board: boardID, to: folder.id)
                            await organization.setSection(SidebarSections.folderID(folder.id), collapsed: false)
                        }
                    })
            }
    }
}

extension UTType {
    /// O arrasto da linha de um mural da barra lateral até o cabeçalho de uma pasta de murais. Declarado em `Mural-Info.plist`
    /// (`UTExportedTypeDeclarations`), como `muralPackage`. Conforma a `public.data`, não a texto: arrastar texto solto para o
    /// cabeçalho não deve nem realçá-lo.
    nonisolated static let muralBoardReference = UTType(exportedAs: "com.joaocosta.mural.board-reference", conformingTo: .data)
}

/// O que viaja ao arrastar a linha de um mural até o cabeçalho de uma pasta de murais: só o id, num tipo próprio.
nonisolated struct BoardReference: Codable, Transferable, Equatable, Sendable {
    let boardID: BoardID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .muralBoardReference)
    }
}

import Foundation
import MuralKit
import SwiftUI

extension BoardWindowSession {
    /// O mural é do próprio usuário: nem zona compartilhada por outra pessoa, nem arquivo importado (`imported`, de
    /// `RemoteContentConsent`, que não some quando a pessoa permite as buscas). Só num mural assim um cartão de Atalhos roda o atalho.
    func isOwnBoard(imported: Bool) -> Bool {
        cloud?.database != .shared && !imported
    }

    /// Cria um cartão de app para cada rascunho, na pasta pedida, com uma entrada de desfazer só.
    @discardableResult
    func importAppLinks(
        _ drafts: [AppLinkDraft], into folderID: UUID?, at anchor: BoardPoint? = nil, animation: Animation? = nil,
        undoName: LocalizedStringResource? = nil
    ) -> [UUID] {
        guard acceptsPersistence(for: boardID, generation: presentationGeneration), !isClosed, let model, !drafts.isEmpty else {
            return []
        }
        let created = withAnimation(animation) { model.importAppLinks(drafts, into: folderID, at: anchor) }
        guard !created.isEmpty else { return [] }
        let apps = Set(drafts.map(\.app))
        let name: LocalizedStringResource
        if let undoName {
            name = undoName
        } else if apps.count == 1, let appName = apps.first?.displayName {
            name = "Adicionar \(appName)"
        } else {
            name = "Adicionar Cartões de App"
        }
        recordCreation(name, items: Set(created))
        captureBoardIfNeeded()
        return created
    }

    /// Cria o cartão a partir do texto da folha. O destino (`folderID`, `anchor`) é o de quando a folha abriu.
    /// - Returns: a mensagem de erro para a folha mostrar, ou `nil` quando o cartão foi criado.
    func addAppLink(draft: AppLinkDraft, into folderID: UUID?, at anchor: BoardPoint?) -> String? {
        guard !isClosed, let model else {
            return String(localized: "O mural não está aberto.", comment: "Erro ao adicionar um cartão de app a um mural que fechou")
        }
        if model.isReadOnly {
            return String(
                localized: "Este mural é somente leitura.", comment: "Erro ao adicionar um cartão de app a um mural somente leitura")
        }
        guard !importAppLinks([draft], into: folderID, at: anchor).isEmpty else {
            return String(localized: "Este item já está no mural.", comment: "Erro ao adicionar um cartão de app que já existe no mural")
        }
        return nil
    }
}

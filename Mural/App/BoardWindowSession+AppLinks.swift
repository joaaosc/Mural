import Foundation
import MuralKit
import SwiftUI

extension BoardWindowSession {
    /// O mural é do próprio usuário: nem zona compartilhada por outra pessoa, nem arquivo importado que ainda não ganhou permissão
    /// (`consentBlocked`, de `RemoteContentConsent`). Só num mural assim um cartão de Atalhos roda o atalho.
    func isOwnBoard(consentBlocked: Bool) -> Bool {
        cloud?.database != .shared && !consentBlocked
    }

    /// Cria um cartão de app para cada rascunho, na pasta pedida, com uma entrada de desfazer só.
    @discardableResult
    func importAppLinks(
        _ drafts: [AppLinkDraft], into folderID: UUID?, at anchor: BoardPoint? = nil, animation: Animation? = nil
    ) -> [UUID] {
        guard acceptsPersistence(for: boardID, generation: presentationGeneration), !isClosed, let model, !drafts.isEmpty else {
            return []
        }
        let created = withAnimation(animation) { model.importAppLinks(drafts, into: folderID, at: anchor) }
        guard !created.isEmpty else { return [] }
        let apps = Set(drafts.map(\.app))
        let name = apps.count == 1 ? "Adicionar \(apps.first?.displayName ?? "Cartão de App")" : "Adicionar Cartões de App"
        recordCreation(name, items: Set(created))
        captureBoardIfNeeded()
        return created
    }

    /// Cria o cartão a partir do texto da folha. O destino (`folderID`, `anchor`) é o de quando a folha abriu.
    /// - Returns: a mensagem de erro para a folha mostrar, ou `nil` quando o cartão foi criado.
    func addAppLink(draft: AppLinkDraft, into folderID: UUID?, at anchor: BoardPoint?) -> String? {
        guard !isClosed, let model else { return "O mural não está aberto." }
        if model.isReadOnly { return "Este mural é somente leitura." }
        guard !importAppLinks([draft], into: folderID, at: anchor).isEmpty else { return "Este item já está no mural." }
        return nil
    }
}

import Foundation
import MuralKit

extension BoardWindowSession {
    /// Cria um cartão de app a partir do endereço colado na folha.
    /// - Returns: a mensagem de erro para a folha mostrar, ou `nil` quando o cartão foi criado.
    func addAppLink(from text: String, into folderID: UUID?) -> String? {
        guard !isClosed, let model else { return "O mural não está aberto." }
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), let draft = AppLinkClassifier.classify(url)
        else { return "Este endereço não é de um app da Apple que o Mural reconhece." }
        let created = model.importAppLinks([draft], into: folderID, at: visibleBoardAnchor)
        guard !created.isEmpty else { return model.isReadOnly ? "Este mural é somente leitura." : "Este item já está no mural." }
        recordCreation("Adicionar Cartão de App", items: Set(created))
        captureBoardIfNeeded()
        return nil
    }
}

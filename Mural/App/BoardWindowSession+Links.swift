import Foundation
import MuralKit
import SwiftUI

extension BoardWindowSession {
    /// Cria um cartão de link para cada rascunho válido do lote, na pasta e âncora capturadas ao abrir a folha,
    /// com uma única entrada no desfazer ("Importar Links").
    /// - Returns: mensagem de erro para a folha exibir, ou `nil` quando ao menos um cartão foi criado.
    @discardableResult
    func addLinks(
        _ drafts: [LinkDraft], into folderID: UUID?, at anchor: BoardPoint? = nil, animation: Animation? = nil
    ) -> String? {
        guard !isClosed, let model else {
            return String(
                localized: "O mural não está aberto.",
                comment: "Erro ao adicionar um cartão de app a um mural que fechou")
        }
        guard !model.isReadOnly else {
            return String(
                localized: "Este mural é somente leitura.",
                comment: "Erro ao adicionar um cartão de app a um mural somente leitura")
        }
        guard acceptsPersistence(for: boardID, generation: presentationGeneration) else {
            return String(
                localized: "Este mural não aceita novos itens agora.",
                comment: "Erro quando o mural não pode receber conteúdo")
        }
        let created = withAnimation(animation) {
            model.importLinks(drafts, into: folderID, at: anchor)
        }
        guard !created.isEmpty else {
            return String(
                localized: "Nenhum dos endereços informados pôde virar um cartão.",
                comment: "Erro na folha Adicionar links quando nenhum endereço válido foi criado")
        }
        recordCreation(LocalizedStringResource("Importar Links"), items: Set(created.map(\.id)))
        captureBoardIfNeeded()
        return nil
    }
}

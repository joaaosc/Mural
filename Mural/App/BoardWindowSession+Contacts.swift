import Foundation
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

extension BoardWindowSession {
    /// O armazém das fotos dos contatos desta sessão, criado na primeira vez. `nil` sem o mural carregado.
    func contactThumbnailStore() -> ContactThumbnailStore? {
        if let contactThumbnails { return contactThumbnails }
        guard let model else { return nil }
        let files = LinkPreviewFiles(directory: LaunchConfiguration.linkPreviewsDirectory(for: boardID))
        let store = ContactThumbnailStore(model: model, files: files, isActive: { [weak self] in self.map { !$0.isClosed } ?? false })
        contactThumbnails = store
        return store
    }

    /// Cria um cartão de contato para cada rascunho, na pasta pedida, com uma entrada de desfazer só ("Adicionar Contato"), e manda
    /// gravar as fotos.
    @discardableResult
    func importContacts(
        _ drafts: [ContactDraft], into folderID: UUID?, at anchor: BoardPoint? = nil, animation: Animation?
    ) -> [UUID] {
        guard acceptsPersistence(for: boardID, generation: presentationGeneration), !isClosed, let model else { return [] }
        let created = withAnimation(animation) {
            model.importContacts(drafts.map(\.snapshot), into: folderID, at: anchor)
        }
        if created.isEmpty {
            model.lastError = String(localized: "Nenhum dos contatos pôde virar um cartão.", comment: "Erro ao importar contatos")
        } else {
            contactThumbnailStore()?.store(drafts, for: created)
            recordCreation(created.count == 1 ? "Adicionar Contato" : "Adicionar Contatos", items: Set(created.map(\.id)))
        }
        captureBoardIfNeeded()
        return created.map(\.id)
    }

    /// Começa a escolha de contatos para o mural: abre o painel de arquivos de vCard (o mesmo caminho do editor de texto, que não
    /// precisa de acesso à agenda nem de permissão nova). O destino é o de agora, como em `beginFileImport`.
    ///
    /// Nos testes de interface o painel é falso (`LaunchConfiguration.contactPickerSamples`): os contatos de exemplo entram na hora,
    /// sem abrir painel e sem tocar nos contatos de quem roda o teste.
    func beginContactImport(folderID: UUID?, anchor: BoardPoint?) {
        guard !isClosed else { return }
        if let samples = LaunchConfiguration.contactPickerSamples() {
            importContacts(samples, into: folderID, at: anchor ?? visibleBoardAnchor, animation: nil)
            return
        }
        beginFileImport(folderID: folderID, types: [.vCard], anchor: anchor, asContacts: true)
    }

    /// Lê os vCards escolhidos no painel (fora do ator principal, com o escopo de segurança aberto) e cria os cartões. O destino é o
    /// de quando o painel abriu; se o mural mudou nesse meio-tempo, a importação é descartada.
    /// - Returns: a frase do erro da sessão (mural trocado) ou `nil`; arquivo sem contato legível avisa pelo modelo.
    func importContactFiles(_ urls: [URL], destination: BoardImportDestination) async -> String? {
        let drafts = await Self.readContactFiles(urls)
        guard !isClosed, boardID == destination.boardID, presentationEpoch == destination.presentationEpoch else {
            return String(
                localized: "A importação foi descartada porque o mural mudou enquanto o painel estava aberto.",
                comment: "Erro de importação: o mural mudou enquanto o painel de escolher arquivos estava aberto")
        }
        guard !drafts.isEmpty else {
            model?.lastError = String(
                localized: "Os arquivos escolhidos não têm nenhum contato legível.", comment: "Erro ao importar arquivos de contato (vCard)"
            )
            return nil
        }
        importContacts(drafts, into: destination.folderID, at: destination.anchor, animation: nil)
        return nil
    }

    @concurrent
    private nonisolated static func readContactFiles(_ urls: [URL]) async -> [ContactDraft] {
        // O painel já abriu o escopo; abrir de novo é inofensivo e deixa o tempo de vida claro (como `SecurityScopedAccess`).
        let opened = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { for url in opened { url.stopAccessingSecurityScopedResource() } }
        return ContactVCardReader.drafts(fromFiles: urls)
    }
}

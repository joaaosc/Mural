import AppKit
import MuralKit

extension BoardWindowSession {
    /// Pede a conferência sem empilhar: ficar pronto e voltar ao app em seguida dividem a mesma rodada em andamento.
    func requestFileReferenceRefresh() {
        guard fileReferenceRefreshTask == nil else { return }
        fileReferenceRefreshTask = Task { [weak self] in
            await self?.refreshFileReferences()
            self?.fileReferenceRefreshTask = nil
        }
    }

    /// Confere referências com marcador de acesso: relê nome, tamanho e caminho de quem existe e marca quem sumiu.
    /// A resolução dos marcadores toca o disco, então roda fora do ator principal, com cópias; só grava quando algo mudou.
    func refreshFileReferences() async {
        guard let model, !isClosed else { return }
        let epoch = presentationEpoch
        let pending = model.fileReferenceItems.compactMap { item in item.fileReference.map { (item.id, $0) } }
        guard !pending.isEmpty else { return }
        let results = await Self.resolveReferences(pending)
        guard !Task.isCancelled, !isClosed, presentationEpoch == epoch else { return }
        var changed = false
        for (id, before, resolution) in results {
            // Se o cartão mudou enquanto o disco era lido, esta rodada já está velha: a próxima confere de novo.
            guard model.item(id: id)?.fileReference == before else { continue }
            switch resolution {
            case .found(let refreshed, _):
                if model.refreshFileReference(itemID: id, with: refreshed) { changed = true }
            case .missing:
                if model.markFileReferenceMissing(itemID: id) { changed = true }
            }
        }
        if changed { captureBoardIfNeeded() }
    }

    @concurrent
    private nonisolated static func resolveReferences(
        _ items: [(UUID, FileReferenceInfo)]
    ) async -> [(UUID, FileReferenceInfo, FileReferenceResolver.Resolution)] {
        var results: [(UUID, FileReferenceInfo, FileReferenceResolver.Resolution)] = []
        for (id, info) in items {
            guard !Task.isCancelled else { return [] }
            if let resolution = FileReferenceResolver.resolveBookmarked(info) {
                results.append((id, info, resolution))
            }
        }
        return results
    }
}

/// Mostrar no Finder e abrir uma referência a arquivo. O acesso de sandbox vem do marcador e dura só a chamada; sem marcador
/// (cartão de outro Mac) ou com o alvo ausente, não faz nada. Não depende da sessão: o menu do cartão e a página usam igual.
enum FileReferenceOpener {
    static func reveal(_ item: BoardItem, in model: BoardModel) {
        access(item, in: model) { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    static func open(_ item: BoardItem, in model: BoardModel) {
        access(item, in: model) { NSWorkspace.shared.open($0) }
    }

    private static func access(_ item: BoardItem, in model: BoardModel, perform: (URL) -> Void) {
        guard let info = model.item(id: item.id)?.fileReference else { return }
        FileReferenceResolver.withAccess(
            to: info, onRefresh: { model.refreshFileReference(itemID: item.id, with: $0) }, perform)
    }
}

import MuralKit

extension BoardWindowSession {
    /// Com o consentimento da pessoa, tira os diagramas que não puderam ser lidos e volta a gravar o mural. Não entra no desfazer:
    /// o que não foi lido não tem como voltar. A gravação sai pelo autosave de sempre, mesmo que sobrem diagramas legíveis
    /// (`BoardSession.update` conta os ilegíveis).
    @discardableResult
    func discardUnreadableDiagrams() -> Bool {
        guard !isClosed, let model, model.discardUnreadableDiagrams() else { return false }
        captureBoardIfNeeded()
        return true
    }
}

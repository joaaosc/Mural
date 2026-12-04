import Foundation

/// Tinta desenhada à mão livre no mural: pôr um traço, apagar traços e limpar tudo.
@MainActor
extension BoardModel {
    /// Põe um traço novo por cima dos outros (regras em `Board.addStroke`: o traço é normalizado, e um traço sem pontos válidos
    /// ou com um id que já está no mural não entra).
    /// - Returns: `false` quando o traço não entrou; num mural só para ver, com a persistência suspensa ou cheio
    ///   (`Board.maximumInkStrokes` traços ou `Board.maximumInkPoints` pontos), `lastError` explica.
    @discardableResult
    public func addStroke(_ stroke: InkStroke) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        // Como nas remoções: com a gravação suspensa, o traço sumiria ao fechar o mural sem a pessoa saber.
        guard !isPersistenceSuspended else {
            lastError = "Não foi possível desenhar: a persistência está suspensa."
            return false
        }
        guard board.ink.count < Board.maximumInkStrokes else {
            lastError =
                "Este mural já tem o máximo de \(Board.maximumInkStrokes.formatted()) traços de tinta. Apague alguns para desenhar mais."
            return false
        }
        // Normalizado aqui para saber quantos pontos o traço soma; normalizar de novo em `Board.addStroke` não muda nada.
        let normalized = stroke.normalized()
        guard board.inkPointCount + normalized.points.count <= Board.maximumInkPoints else {
            lastError =
                "A tinta deste mural chegou ao limite de \(Board.maximumInkPoints.formatted()) pontos. Apague alguns traços para desenhar mais."
            return false
        }
        // Numa cópia: chamar o mutador direto em `board` dispararia o `didSet` (revisão nova e caches limpos) mesmo sem mudança.
        var candidate = board
        guard candidate.addStroke(normalized) else { return false }
        board = candidate
        persist()
        return true
    }

    /// Apaga os traços com estes ids (uma passada do apagador); ids desconhecidos são ignorados.
    /// - Returns: `false` quando nenhum traço saiu, o mural é só para ver, a persistência está suspensa ou a gravação imediata
    ///   falhou (`lastError` explica os três últimos).
    @discardableResult
    public func removeStrokes(ids: Set<UUID>) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        var candidate = board
        guard candidate.removeStrokes(ids: ids) > 0 else { return false }
        return commitInkRemoval(candidate, failure: "Não foi possível apagar os traços")
    }

    /// Apaga toda a tinta do mural.
    /// - Returns: `false` quando não havia tinta, o mural é só para ver, a persistência está suspensa ou a gravação imediata
    ///   falhou (`lastError` explica os três últimos).
    @discardableResult
    public func clearInk() -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        var candidate = board
        guard candidate.clearInk() > 0 else { return false }
        return commitInkRemoval(candidate, failure: "Não foi possível limpar a tinta")
    }

    /// Como em `deleteFreeText`: apagar é a ação que não se quer perder pela metade, então no modo imediato o mural sem os
    /// traços é gravado antes de valer em memória; se a gravação falha, a tela continua mostrando o que está no disco.
    private func commitInkRemoval(_ candidate: Board, failure: String) -> Bool {
        guard !isPersistenceSuspended else {
            lastError = "\(failure): a persistência está suspensa."
            return false
        }
        if persistence == .immediate {
            do {
                try store.save(candidate)
            } catch {
                lastError = "\(failure): \(ErrorMessage.message(for: error))"
                return false
            }
        }
        board = candidate
        return true
    }
}

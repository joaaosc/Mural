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
            lastError = String(
                localized: "Não foi possível desenhar: a persistência está suspensa.", bundle: #bundle,
                comment: "Aviso: a gravação do mural está suspensa e por isso o desenho não foi aceito.")
            return false
        }
        guard board.ink.count < Board.maximumInkStrokes else {
            lastError = String(
                localized:
                    "Este mural já tem o máximo de \(Board.maximumInkStrokes.formatted()) traços de tinta. Apague alguns para desenhar mais.",
                bundle: #bundle,
                comment:
                    "Aviso ao desenhar: o limite de traços foi atingido. O valor é o limite, já formatado. «mural» é o quadro de cartões do app."
            )
            return false
        }
        // Normalizado aqui para saber quantos pontos o traço soma; normalizar de novo em `Board.addStroke` não muda nada.
        let normalized = stroke.normalized()
        guard board.inkPointCount + normalized.points.count <= Board.maximumInkPoints else {
            lastError = String(
                localized:
                    "A tinta deste mural chegou ao limite de \(Board.maximumInkPoints.formatted()) pontos. Apague alguns traços para desenhar mais.",
                bundle: #bundle,
                comment:
                    "Aviso ao desenhar: o limite de pontos de tinta foi atingido. O valor é o limite, já formatado. «mural» é o quadro de cartões do app."
            )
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
        return commitInkRemoval(candidate, failure: .strokes)
    }

    /// Apaga toda a tinta do mural.
    /// - Returns: `false` quando não havia tinta, o mural é só para ver, a persistência está suspensa ou a gravação imediata
    ///   falhou (`lastError` explica os três últimos).
    @discardableResult
    public func clearInk() -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        var candidate = board
        guard candidate.clearInk() > 0 else { return false }
        return commitInkRemoval(candidate, failure: .all)
    }

    /// Como em `deleteFreeText`: apagar é a ação que não se quer perder pela metade, então no modo imediato o mural sem os
    /// traços é gravado antes de valer em memória; se a gravação falha, a tela continua mostrando o que está no disco.
    private func commitInkRemoval(_ candidate: Board, failure: InkRemoval) -> Bool {
        guard !isPersistenceSuspended else {
            lastError = failure.suspendedMessage
            return false
        }
        if persistence == .immediate {
            do {
                try store.save(candidate)
            } catch {
                lastError = failure.failureMessage(for: error)
                return false
            }
        }
        board = candidate
        return true
    }
}

/// O que se tentou apagar da tinta, para cada aviso de falha ser uma frase inteira (traduzível sem montar pedaços).
private enum InkRemoval {
    case strokes
    case all

    var suspendedMessage: String {
        switch self {
        case .strokes:
            String(
                localized: "Não foi possível apagar os traços: a persistência está suspensa.", bundle: #bundle,
                comment: "Aviso: a gravação do mural está suspensa e por isso os traços de tinta não foram apagados.")
        case .all:
            String(
                localized: "Não foi possível limpar a tinta: a persistência está suspensa.", bundle: #bundle,
                comment: "Aviso: a gravação do mural está suspensa e por isso a tinta não foi limpa.")
        }
    }

    func failureMessage(for error: any Error) -> String {
        switch (self, ErrorMessage.specificMessage(for: error)) {
        case (.strokes, let reason?):
            String(
                localized: "Não foi possível apagar os traços: \(reason)", bundle: #bundle,
                comment: "Aviso ao apagar traços de tinta. O valor é o motivo, uma frase completa já traduzida.")
        case (.strokes, nil):
            String(
                localized: "Não foi possível apagar os traços.", bundle: #bundle,
                comment: "Aviso ao apagar traços de tinta, sem motivo específico.")
        case (.all, let reason?):
            String(
                localized: "Não foi possível limpar a tinta: \(reason)", bundle: #bundle,
                comment: "Aviso ao limpar toda a tinta do mural. O valor é o motivo, uma frase completa já traduzida.")
        case (.all, nil):
            String(
                localized: "Não foi possível limpar a tinta.", bundle: #bundle,
                comment: "Aviso ao limpar toda a tinta do mural, sem motivo específico.")
        }
    }
}

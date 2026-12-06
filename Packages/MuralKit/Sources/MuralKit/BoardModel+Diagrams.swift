import Foundation

@MainActor
extension BoardModel {
    /// Põe um diagrama novo no mural. Sem nós ele é recusado: seria um quadro invisível que ainda passa o mural para o formato dos
    /// diagramas (e o tira das builds anteriores). A leitura continua aceitando o diagrama vazio já gravado (`BoardDiagram.isValid`).
    @discardableResult
    public func addDiagram(_ diagram: BoardDiagram) -> Bool {
        guard !isReadOnly, !isPersistenceSuspended, !diagram.diagram.nodes.isEmpty, diagram.isValid,
            board.diagrams.count < Board.maximumDiagrams,
            !board.diagrams.contains(where: { $0.id == diagram.id }),
            !board.items.contains(where: { $0.id == diagram.id }),
            !board.freeTexts.contains(where: { $0.id == diagram.id }),
            !board.connectors.contains(where: { $0.id == diagram.id })
        else { return false }
        var candidate = board
        candidate.diagrams.append(diagram)
        return saveDiagramCandidate(candidate)
    }

    @discardableResult
    public func updateDiagram(_ diagram: BoardDiagram) -> Bool {
        guard !isReadOnly, !isPersistenceSuspended, diagram.isValid,
            let index = board.diagrams.firstIndex(where: { $0.id == diagram.id }),
            board.diagrams[index] != diagram
        else { return false }
        var candidate = board
        candidate.diagrams[index] = diagram
        return saveDiagramCandidate(candidate)
    }

    @discardableResult
    public func deleteDiagram(id: UUID) -> Bool {
        guard !isReadOnly, !isPersistenceSuspended,
            let index = board.diagrams.firstIndex(where: { $0.id == id })
        else { return false }
        var candidate = board
        candidate.diagrams.remove(at: index)
        return saveDiagramCandidate(candidate)
    }

    private func saveDiagramCandidate(_ proposed: Board) -> Bool {
        var candidate = proposed
        candidate.formatVersion = candidate.requiredFormatVersion
        if persistence == .immediate {
            do { try store.save(candidate) } catch {
                lastError =
                    switch ErrorMessage.specificMessage(for: error) {
                    case let reason?:
                        String(
                            localized: "Não foi possível salvar o diagrama: \(reason)", bundle: #bundle,
                            comment: "Aviso ao gravar um diagrama. O valor é o motivo, uma frase completa já traduzida.")
                    case nil:
                        String(
                            localized: "Não foi possível salvar o diagrama.", bundle: #bundle,
                            comment: "Aviso ao gravar um diagrama, sem motivo específico.")
                    }
                return false
            }
        }
        board = candidate
        return true
    }
}

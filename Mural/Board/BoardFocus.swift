import Foundation
import MuralKit
import Observation

/// O que está em destaque no mural agora: a pasta em foco (sob o ponteiro), o cartão
/// sendo arrastado, a pasta que o receberia se fosse solto e os filtros da barra (tipo e cor).
///
/// Fica fora da view para as regras de esmaecer e empilhar poderem ser testadas.
struct BoardFocus: Equatable {
    var hoveredFolder: UUID?
    var dragged: UUID?
    /// Pasta elegível sob o ponteiro: soltar agora guarda o cartão nela.
    var dropTarget: UUID?
    var filter: BoardFilter?
    var colorFilter: TagColor?

    /// Os diagramas ficam acima dos cartões e abaixo dos textos livres.
    static let diagramLayer: Double = 50
    /// A camada dos textos livres: acima de qualquer cartão em repouso.
    static let freeTextLayer: Double = 100
    /// A camada do véu que esmaece o mural com uma pasta em foco (`FolderFocusVeil`): acima dos textos livres, que ele também cobre.
    static let veilLayer: Double = 200
    /// A partir daqui fica quem não pode esmaecer enquanto o véu está montado: a pasta em foco, a pasta de destino e o cartão
    /// arrastado, nessa ordem de baixo para cima.
    static let aboveVeilLayer: Double = 300

    /// Há uma pasta em foco: o véu cobre o resto do mural.
    var hasVeil: Bool { hoveredFolder != nil }

    /// Destaque do cartão (1 = normal): o arrastado e a pasta de destino nunca esmaecem; os outros seguem os filtros. A pasta em
    /// foco não muda o destaque de ninguém: quem esmaece o resto do mural é o véu, uma camada só por cima de todos, em vez de um
    /// filtro em cada cartão.
    func emphasis(for item: BoardItem) -> Double {
        if item.id == dragged || item.id == dropTarget { return 1 }
        return BoardFilter.emphasis(for: item, kind: filter, color: colorFilter)
    }

    /// Empilhamento: o arrastado por cima de tudo, a pasta de destino logo abaixo dele e, com um filtro, os destacados à frente
    /// dos esmaecidos. Como o esmaecido continua sólido, um cartão apagado por cima esconderia parte do destacado. As fotos ficam
    /// sempre abaixo dos demais cartões (as esmaecidas ainda mais embaixo), exceto enquanto arrastadas. Com o véu montado, a
    /// pasta em foco, o destino e o arrastado sobem para cima dele, na mesma ordem entre si; o resto não muda de camada.
    func layer(for item: BoardItem, emphasis: Double? = nil) -> Double {
        if hasVeil, let rank = rankAboveVeil(of: item.id) { return Self.aboveVeilLayer + rank }
        if item.id == dragged { return 4 }
        if item.id == dropTarget { return 3 }
        let isDimmed = (emphasis ?? self.emphasis(for: item)) < 1
        if item.kind == .image { return isDimmed ? -2 : -1 }
        return isDimmed ? 0 : 1
    }

    /// A ordem acima do véu: arrastado, destino e pasta em foco; `nil` para quem fica por baixo dele.
    private func rankAboveVeil(of id: UUID) -> Double? {
        if id == dragged { return 2 }
        if id == dropTarget { return 1 }
        if id == hoveredFolder { return 0 }
        return nil
    }
}

/// A pasta em foco no mural (a do ponteiro), guardada fora do estado do mural: o ponteiro entra e sai das pastas o tempo todo, e o
/// corpo do mural, que monta todos os cartões, não depende disto. Leem `folder` só o véu (`FolderFocusVeil`), a prévia na pasta
/// (`FolderPeekHost`) e a camada das pastas e do cartão arrastado (`FolderFocusLayer`); quem grava são os manipuladores do
/// ponteiro e dos arrastos.
///
/// Com o mural parado, a pasta só entra em foco depois de o ponteiro ficar `entryDelay` sobre ela: passar o ponteiro de raspão
/// por cima de várias pastas não abre e fecha uma prévia em cada uma.
@MainActor
@Observable
final class FolderFocus {
    /// Quanto o foco espera depois de o ponteiro sair da pasta e da prévia dela.
    static let exitGrace: Duration = .milliseconds(150)
    /// Quanto o ponteiro fica sobre uma pasta, com o mural parado, antes de ela entrar em foco.
    static let entryDelay: Duration = .milliseconds(300)
    /// Quanto o ponteiro fica sobre a pasta antes de a prévia ser montada, invisível: passar de raspão não monta nada.
    static let mountDelay: Duration = .milliseconds(100)

    /// A pasta em foco: a prévia dela está aberta e o véu esmaece o resto do mural.
    private(set) var folder: UUID?
    /// A pasta sob o ponteiro há `mountDelay`, esperando `entryDelay` para entrar em foco: a prévia dela já é montada, invisível.
    private(set) var arriving: UUID?
    /// A pasta que acabou de sair de foco, enquanto o véu ainda some na tela (a saída anima): ela, a pasta de destino e o cartão
    /// arrastado continuam acima dele até o fim, senão apareceriam esmaecidos por baixo do véu meio opaco. O véu a solta quando
    /// termina de sumir (`veilDidLeave`); outra pasta entrando em foco a solta na hora.
    private(set) var leaving: UUID?
    /// A mesma pasta, lida sem observação: o recorte do mural a mantém montada quando a rolagem ou o zoom refazem o corpo dele
    /// (sem ela na árvore, a saída do ponteiro nunca chegaria e o foco ficaria preso), sem o corpo passar a depender do foco.
    /// Enquanto o corpo não é refeito, a pasta em foco está sob o ponteiro, então já está montada.
    @ObservationIgnored private(set) var folderIgnoringObservation: UUID?
    /// Pasta sob o ponteiro agora (o cartão dela ou a prévia), atualizada mesmo durante um arrasto; vira o foco ao soltar.
    @ObservationIgnored var pointerFolder: UUID?
    /// Saída adiada do foco: o ponteiro atravessa o vão entre a pasta e a prévia sem ela piscar. Voltar cancela.
    @ObservationIgnored var exitTask: Task<Void, Never>?
    /// Entrada adiada do foco (`entryDelay`): sair da pasta antes disso cancela.
    @ObservationIgnored private var entryTask: Task<Void, Never>?
    /// Quantas saídas do foco já houve: o fim de uma saída antiga (o ponteiro voltou e saiu de novo antes de o véu sumir) não
    /// solta a pasta no meio da saída nova.
    @ObservationIgnored private(set) var exits = 0

    #if DEBUG
    /// Quantas vezes o corpo do mural e o véu foram avaliados com este foco (só nos testes).
    @ObservationIgnored private(set) var evaluations = Evaluations()
    #endif

    isolated deinit {
        entryTask?.cancel()
        exitTask?.cancel()
    }

    /// Põe a pasta em foco (`nil` tira o foco). Gravar o mesmo valor não avisa ninguém: o ponteiro indo da pasta para a prévia dela
    /// pede o mesmo foco de novo. Desfaz a espera de uma entrada: quem chama decide agora.
    func show(_ folderID: UUID?) {
        cancelArrival()
        folderIgnoringObservation = folderID
        guard folder != folderID else { return }
        if folderID == nil { exits += 1 }
        leaving = folderID == nil ? folder : nil
        folder = folderID
    }

    /// Começa a esperar a intenção do ponteiro sobre `folderID`; outra pasta recomeça a espera. A prévia é montada no meio da
    /// espera, para o custo de montá-la cair antes da entrada sem pesar em cada pasta que o ponteiro só atravessa.
    private func arrive(at folderID: UUID, isDragging: @escaping () -> Bool) {
        entryTask?.cancel()
        if arriving != nil { arriving = nil }
        entryTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.mountDelay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.arriving = folderID
            do { try await Task.sleep(for: Self.entryDelay - Self.mountDelay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.entryTask = nil
            if self.pointerFolder == folderID, !isDragging() { self.show(folderID) } else { self.cancelArrival() }
        }
    }

    private func cancelArrival() {
        entryTask?.cancel()
        entryTask = nil
        if arriving != nil { arriving = nil }
    }

    /// O véu terminou de sumir na saída número `exit`: quem estava acima dele volta à camada de repouso.
    func veilDidLeave(after exit: Int) {
        guard exit == exits, leaving != nil else { return }
        leaving = nil
    }

    /// O ponteiro entrou ou saiu de uma pasta (o cartão dela ou a prévia). Com o mural livre (`isIdle`: sem arrasto nem laço de
    /// seleção), entrar espera `entryDelay` e só então vira o foco, se o ponteiro continuar ali; com uma pasta já em foco ou o véu
    /// ainda sumindo, trocar de pasta é na hora. Sair espera `exitGrace`, para o ponteiro atravessar o vão até a prévia sem ela
    /// piscar, e voltar antes disso cancela a saída. Um arrasto começado durante uma das esperas (`isDragging`, lido no fim dela)
    /// não segura nem abre a prévia.
    func pointerMoved(over folderID: UUID, inside: Bool, isIdle: Bool, isDragging: @escaping () -> Bool) {
        pointerFolder = inside ? folderID : (pointerFolder == folderID ? nil : pointerFolder)
        guard isIdle else { return }
        exitTask?.cancel()
        exitTask = nil
        if let pointerFolder {
            if folder != nil || leaving != nil {
                show(pointerFolder)
            } else if inside {
                arrive(at: pointerFolder, isDragging: isDragging)
            }
            return
        }
        cancelArrival()
        guard folder != nil else { return }
        exitTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.exitGrace) } catch { return }
            guard !Task.isCancelled, let self else { return }
            if self.pointerFolder == nil || isDragging() { self.show(nil) }
        }
    }
}

#if DEBUG
/// Os testes provam com estas contagens que o ponteiro entrar e sair de uma pasta reavalia o véu, e não o mural.
extension FolderFocus {
    struct Evaluations: Equatable {
        var canvas = 0
        var veil = 0
    }

    func noteEvaluation(_ counter: WritableKeyPath<Evaluations, Int>) {
        evaluations[keyPath: counter] += 1
    }
}
#endif

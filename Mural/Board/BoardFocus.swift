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
    /// Pasta elegível sob o ponteiro, esperando ou já liberada.
    var dropTarget: UUID?
    /// A pasta de destino já esperou o suficiente e aceita o cartão.
    var dropArmed = false
    var filter: BoardFilter?
    var colorFilter: TagColor?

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
@MainActor
@Observable
final class FolderFocus {
    /// A pasta em foco: a prévia dela está aberta e o véu esmaece o resto do mural.
    private(set) var folder: UUID?
    /// A mesma pasta, lida sem observação: o recorte do mural a mantém montada quando a rolagem ou o zoom refazem o corpo dele
    /// (sem ela na árvore, a saída do ponteiro nunca chegaria e o foco ficaria preso), sem o corpo passar a depender do foco.
    /// Enquanto o corpo não é refeito, a pasta em foco está sob o ponteiro, então já está montada.
    @ObservationIgnored private(set) var folderIgnoringObservation: UUID?
    /// Pasta sob o ponteiro agora (o cartão dela ou a prévia), atualizada mesmo durante um arrasto; vira o foco ao soltar.
    @ObservationIgnored var pointerFolder: UUID?
    /// Saída adiada do foco: o ponteiro atravessa o vão entre a pasta e a prévia sem ela piscar. Voltar cancela.
    @ObservationIgnored var exitTask: Task<Void, Never>?

    /// Põe a pasta em foco (`nil` tira o foco). Gravar o mesmo valor não avisa ninguém: o ponteiro indo da pasta para a prévia dela
    /// pede o mesmo foco de novo.
    func show(_ folderID: UUID?) {
        folderIgnoringObservation = folderID
        guard folder != folderID else { return }
        folder = folderID
    }
}

#if DEBUG
/// Quantas vezes o corpo do mural e o véu foram avaliados com cada foco: os testes provam com isto que o ponteiro entrar e sair de
/// uma pasta reavalia o véu, e não o mural.
extension FolderFocus {
    struct Evaluations: Equatable {
        var canvas = 0
        var veil = 0
    }

    private static var log: [ObjectIdentifier: Evaluations] = [:]

    var evaluations: Evaluations { Self.log[ObjectIdentifier(self)] ?? Evaluations() }

    func noteEvaluation(_ counter: WritableKeyPath<Evaluations, Int>) {
        Self.log[ObjectIdentifier(self), default: Evaluations()][keyPath: counter] += 1
    }
}
#endif

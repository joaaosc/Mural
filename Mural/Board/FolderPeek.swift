import MuralKit
import SwiftUI

/// Prévia de uma pasta ao passar o ponteiro: até nove cartões de dentro, os mais novos primeiro, na forma e no lado que
/// `FolderPeekLayout` escolheu (fileira, coluna, grade ou leque).
///
/// A view ocupa exatamente `placement.frame` e põe cada cartão no quadro dele; quem chama a posiciona em volta da pasta.
struct FolderPeek: View {
    let content: FolderPeekContent
    let model: BoardModel
    let hero: HeroContext
    var onOpenChild: (UUID) -> Void
    /// Ponteiro entrando ou saindo da prévia; também avisa a saída quando a prévia some com o ponteiro em cima.
    var onHover: (Bool) -> Void

    var body: some View {
        let placement = content.placement
        let isFan = placement.arrangement == .fan
        Group {
            if content.entries.isEmpty {
                Text("Pasta vazia — arraste um cartão até ela ou abra e cole links, imagens ou texto com ⌘V")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    // O motor reserva o tamanho nominal do aviso e escolhe o lado; à esquerda o texto encosta na pasta.
                    .multilineTextAlignment(placement.side == .leading ? .trailing : .leading)
                    .frame(
                        width: placement.frame.width, height: placement.frame.height,
                        alignment: placement.side == .leading ? .topTrailing : .topLeading)
            } else {
                ZStack(alignment: .topLeading) {
                    ForEach(content.entries) { entry in
                        let tile = entry.tile
                        CardButton(item: entry.item, model: model, hero: hero.peekCard(entry.item.id)) { onOpenChild(entry.item.id) }
                            .frame(width: tile.frame.width, height: tile.frame.height)
                            // No leque os cartões se sobrepõem: a sombra separa um do outro. O vídeo fica sem ela, como no mural.
                            // Ela mora numa forma por trás do cartão, nunca no cartão: o cartão mantém a mesma árvore em
                            // qualquer forma, e fora do leque não há desfoque nenhum a cada quadro da entrada.
                            .background {
                                if isFan && entry.item.kind != .video {
                                    Theme.shape(for: entry.item.kind)
                                        .fill(.background)
                                        .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
                                }
                            }
                            .rotationEffect(.degrees(tile.rotation))
                            .position(x: tile.frame.x + tile.frame.width / 2, y: tile.frame.y + tile.frame.height / 2)
                            // O mais novo fica por cima, perto da pasta.
                            .zIndex(Double(content.entries.count - entry.index))
                    }
                }
                .frame(width: placement.frame.width, height: placement.frame.height, alignment: .topLeading)
            }
        }
        .onHover(perform: onHover)
        .onDisappear { onHover(false) }
        // O contêiner agrupa os cartões sem escondê-los: cada um continua um botão com o título como rótulo.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conteúdo da pasta \(model.item(id: content.folderID)?.title ?? "")")
        .accessibilityIdentifier("folder-peek")
    }
}

/// A prévia de uma pasta por cima do cartão dela, enquanto ela está em foco (`FolderFocus`). É quem lê a pasta em foco no lugar do
/// mural: o ponteiro entrar e sair da pasta reavalia isto, e não o mural com todos os cartões. A prévia fica fora do quadro da
/// pasta: a pasta não se mexe quando ela aparece. O deslocamento vem depois da transição, para a âncora dela continuar sendo a
/// borda da prévia que fica de frente para a pasta.
///
/// Enquanto a pasta espera a intenção do ponteiro (`FolderFocus.arriving`), a prévia já fica montada, invisível, sem cliques e
/// fora da acessibilidade: montar os cartões e carregar as miniaturas acontece antes da entrada, e não no meio dela.
struct FolderPeekHost: ViewModifier {
    let focus: FolderFocus
    let folderID: UUID
    let reduceMotion: Bool
    /// A prévia de agora (calculada com cache pelo mural), ou `nil` quando a pasta não a mostra (aberta, por exemplo).
    let makeContent: () -> FolderPeekContent?
    let makePeek: (FolderPeekContent) -> FolderPeek

    func body(content: Content) -> some View {
        let isPeeking = focus.folder == folderID
        let isArriving = focus.arriving == folderID
        content.overlay(alignment: .topLeading) {
            // O contêiner é um `ZStack` (e não um `Group`): a animação da entrada e da saída fica só nele, e não no mural.
            ZStack(alignment: .topLeading) {
                if isPeeking || isArriving, let peek = makeContent() {
                    let anchor = Self.anchor(for: peek.placement.side)
                    makePeek(peek)
                        // A mesma view da espera à entrada: só a escala e a opacidade mudam, sem filtro nenhum.
                        .scaleEffect(isPeeking || reduceMotion ? 1 : Self.arrivingScale, anchor: anchor)
                        .opacity(isPeeking ? 1 : 0)
                        .allowsHitTesting(isPeeking)
                        .accessibilityHidden(!isPeeking)
                        // Sem a espera (trocando de uma pasta em foco para outra), a prévia entra do mesmo jeito; sai só esmaecendo.
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: Self.arrivingScale, anchor: anchor)),
                                    removal: .opacity)
                        )
                        .offset(x: peek.placement.frame.x, y: peek.placement.frame.y)
                }
            }
            // Com Reduzir Movimento a escala não muda: só a opacidade anima.
            .animation(.smooth(duration: 0.2), value: isPeeking)
        }
    }

    /// A escala de onde a prévia cresce até o tamanho cheio.
    private static let arrivingScale: CGFloat = 0.96

    /// O ponto da prévia que fica de frente para a pasta: é de onde a prévia cresce.
    private static func anchor(for side: FolderPeekPlacement.Side) -> UnitPoint {
        switch side {
        case .trailing: .leading
        case .leading: .trailing
        case .below: .top
        case .above: .bottom
        }
    }
}

/// O que a prévia de uma pasta mostra: os filhos (os mais novos primeiro) e onde cada um fica.
struct FolderPeekContent: Equatable {
    struct Entry: Identifiable, Equatable {
        let index: Int
        let item: BoardItem
        let tile: FolderPeekPlacement.Tile
        var id: UUID { item.id }
    }

    let folderID: UUID
    let placement: FolderPeekPlacement
    let entries: [Entry]

    /// Quantos filhos a prévia mostra, os mais novos primeiro.
    static func children(of folderID: UUID, in model: BoardModel) -> [BoardItem] {
        Array(model.children(of: folderID).reversed().prefix(FolderPeekLayout.maximumChildren))
    }

    /// Calcula o lugar e a forma da prévia, em pontos do mural.
    /// - Parameters:
    ///   - folder: quadro do cartão da pasta.
    ///   - visible: a parte do mural visível na janela.
    ///   - obstacles: quadros dos outros cartões soltos visíveis.
    static func make(
        folderID: UUID, folder: CGRect, children: [BoardItem], visible: CGRect, obstacles: [CGRect]
    ) -> FolderPeekContent {
        let scale = FolderPeekLayout.tileScale
        let sized = children.map { child in
            let size = BoardLayout.cardSize(for: child)
            // O post-it é pequeno: na grade ele não toma a célula de uma foto, divide uma com outro post-it.
            return FolderPeekLayout.Child(
                id: child.id, size: BoardSize(width: size.width * scale, height: size.height * scale),
                isCompact: child.kind == .sticky)
        }
        let placement = FolderPeekLayout.placement(
            folder: BoardRect(folder), children: sized, visible: BoardRect(visible), obstacles: obstacles.map(BoardRect.init),
            trailingGap: FolderCard.fanReach + FolderPeekLayout.sideGap)
        let byID = Dictionary(children.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let entries = placement.tiles.enumerated().compactMap { index, tile in
            byID[tile.id].map { Entry(index: index, item: $0, tile: tile) }
        }
        return FolderPeekContent(folderID: folderID, placement: placement, entries: entries)
    }
}

/// Guarda a última prévia calculada: o mural pede a prévia a cada avaliação, mas a conta só roda de novo quando a pasta, os
/// filhos, o zoom ou a região visível mudam.
@MainActor
final class FolderPeekCache {
    struct Key: Equatable {
        var folderID: UUID
        var folder: CGRect
        /// A versão do mural: muda com os filhos, os títulos e os vizinhos.
        var revision: UInt64
        var zoom: CGFloat
        var viewport: CGRect
        /// A parte útil da janela, em múltiplos de 8 pt: rolar um pouco não refaz a conta, rolar de verdade sim.
        var usable: CGRect
    }

    private var key: Key?
    private var content: FolderPeekContent?

    func content(for key: Key, make: () -> FolderPeekContent) -> FolderPeekContent {
        if let content, self.key == key { return content }
        let made = make()
        self.key = key
        content = made
        return made
    }
}

extension CGRect {
    /// Cada componente arredondado ao múltiplo de `step` mais próximo.
    func snapped(to step: CGFloat) -> CGRect {
        func snap(_ value: CGFloat) -> CGFloat { (value / step).rounded() * step }
        return CGRect(x: snap(origin.x), y: snap(origin.y), width: snap(width), height: snap(height))
    }
}

extension BoardRect {
    init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}

#if DEBUG
#Preview("Prévia de pasta: fileira, grade e leque", traits: .fixedLayout(width: 560, height: 980)) {
    @Previewable @Namespace var namespace
    let model = BoardModel.preview()
    let hero = HeroContext(namespace: namespace, isEnabled: false, presented: [])
    // Tipos explícitos: a busca com fechamento sem tipo pesa na checagem das prévias.
    let folder: BoardItem = model.rootItems.first { (item: BoardItem) -> Bool in item.title == "The Cottage" }!
    let children: [BoardItem] = FolderPeekContent.children(of: folder.id, in: model)
    let notes: [BoardItem] = Array(children.filter { (item: BoardItem) -> Bool in item.kind == .text }.prefix(3))
    let shapes: [(title: String, items: [BoardItem])] = [
        ("Fileira", Array(children.prefix(2))), ("Leque", notes), ("Grade", children),
    ]
    VStack(alignment: .leading, spacing: 32) {
        ForEach(shapes, id: \.title) { shape in
            let content = FolderPeekContent.make(
                folderID: folder.id, folder: CGRect(x: 0, y: 0, width: 120, height: 160), children: shape.items, visible: .zero,
                obstacles: [])
            VStack(alignment: .leading, spacing: 8) {
                Text(shape.title).font(.headline)
                FolderPeek(content: content, model: model, hero: hero, onOpenChild: { _ in }, onHover: { _ in })
            }
        }
    }
    .padding(32)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Theme.canvas)
}
#endif

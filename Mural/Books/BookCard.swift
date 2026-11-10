import MuralKit
import SwiftUI

/// Cartão de livro, um só para o livro de arquivo (`ItemKind.book`) e para o da loja (`AppLinkApp.books`): a capa dura de
/// `BookCoverView` (vinco discreto da lombada à esquerda, borda de páginas à direita, cantos arredondados só do lado de fora) na
/// proporção 2:3. É conteúdo, não controle: sem vidro, só tecido, imagem e a sombra comum dos cartões.
///
/// Quando o ponteiro pousa no cartão passa uma faixa de luz pela capa, uma vez (`BookGlintEffect`); com Reduzir Movimento, nada.
/// A legenda, as etiquetas e os botões ficam por conta do `CardButton`, iguais aos dos outros cartões.
struct BookCard: View {
    let title: String
    var author: String?
    let origin: LoadedBookCover.Origin

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.cardIsDimmed) private var isDimmed
    @Environment(\.cardIsHovered) private var isHovered
    /// Os pousos do ponteiro que tocaram o brilho. Só este cartão guarda o número, e só muda no pouso: nada por quadro.
    @State private var plays = 0
    @State private var lastPlay = Date.distantPast

    /// A capa mede 2 de largura para 3 de altura: o cartão deste tipo já tem essa proporção, e uma pasta ou grade que o encaixe em
    /// outra deixa a capa inteira, sem esticar, no meio do espaço.
    static func coverWidth(in size: CGSize) -> CGFloat {
        max(0, min(size.width, size.height / 1.5))
    }

    /// Um pouso que vale tocar o brilho: depois de pelo menos 1 s do anterior (o ponteiro que treme na borda não o repete).
    static func shouldPlay(since lastPlay: Date, now: Date) -> Bool {
        now.timeIntervalSince(lastPlay) >= 1
    }

    var body: some View {
        GeometryReader { proxy in
            let width = Self.coverWidth(in: proxy.size)
            LoadedBookCover(title: title, author: author, origin: origin, width: width, showsShadow: false)
                .modifier(BookGlintEffect(plays: plays, size: CGSize(width: width, height: width * 1.5), isEnabled: !reduceMotion))
                // A sombra fora do filtro: ela segue o contorno do livro e não recebe a faixa de luz.
                .cardShadow()
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .contentShape(Theme.shape(for: .book))
        // O ponteiro vem do `CardButton` (que já o acompanha para a música): é o `onHover` de fora do botão, junto dos outros do cartão.
        .onChange(of: isHovered) { _, inside in
            guard inside, !reduceMotion, !isDimmed, Self.shouldPlay(since: lastPlay, now: .now) else { return }
            lastPlay = .now
            plays &+= 1
        }
    }
}

extension BoardItem {
    /// Desenhado pelo `BookCard`: o livro de arquivo e o cartão do Livros.
    var isBookCard: Bool { kind == .book || appLink?.app == .books }
}

extension EnvironmentValues {
    /// O ponteiro está sobre o cartão. Quem o põe é o `CardButton` (só para os tipos que reagem ao pouso: o livro e a música).
    @Entry var cardIsHovered = false
}

#if DEBUG
#Preview("Cartão de livro", traits: .fixedLayout(width: 540, height: 280)) {
    HStack(spacing: 24) {
        BookCard(title: "Dom Casmurro", author: "Machado de Assis", origin: .store(nil))
            .frame(width: 150, height: 225)
        BookCard(title: "Um Título Muito Longo Que Não Cabe em Uma Linha Só da Capa de Tecido", origin: .store(nil))
            .frame(width: 150, height: 225)
        BookCard(title: "Memórias Póstumas de Brás Cubas", author: "Machado de Assis", origin: .store(nil))
            .frame(width: 100, height: 150)
    }
    .padding(24)
    .background(Theme.canvas)
}
#endif

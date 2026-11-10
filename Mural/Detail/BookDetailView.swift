import MuralKit
import SwiftUI
import WebKit

/// Livro (EPUB) na página do cartão: uma página por vez em janela estreita e duas lado a lado em janela larga
/// (`ReadingLayout.bookShowsTwoPages`), no papel do tema do mural e no tamanho de texto da página (⌘= ⌘− ⌘0).
///
/// A página é conteúdo: papel com a forma e a sombra dos cartões, sem vidro. Os botões das bordas, as setas, o espaço e o
/// deslizar de dois dedos viram a página; o indicador embaixo diz o capítulo e a página. A posição (capítulo e fração) é
/// gravada a cada página e restaurada ao reabrir, com o livro escondido até chegar à página guardada.
struct BookDetailView: View {
    let item: BoardItem
    let fileURL: URL?
    let session: BoardWindowSession?

    @State private var controller = BookPageController()
    @Environment(\.readingLayout) private var layout
    @Environment(\.detailTextScale) private var textScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // Contêiner de verdade: os modificadores abaixo não se repetem a cada troca de fase.
        ZStack {
            switch controller.phase {
            case .loading, .reading:
                reader
            case .unsupported(let isProtected):
                BookNoticeView(
                    reason: isProtected ? .protected : .fixedLayout, title: controller.bookTitle ?? item.title,
                    author: controller.author, cover: controller.cover, fileURL: fileURL)
            case .unreadable:
                BookNoticeView(reason: .unreadable, title: item.title, fileURL: fileURL)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.id) { await open() }
        .onDisappear { controller.stop() }
        .onChange(of: style) { _, style in controller.updateStyle(style) }
        .onChange(of: layout) { controller.relayout() }
    }

    private var appearance: PaletteAppearance { PaletteAppearance(colorScheme: colorScheme, contrast: contrast) }

    private var style: BookReaderStyle {
        BookReaderStyle(
            paper: ThemeStore.shared.palette.tones(appearance).paper, isDark: appearance.isDark, textScale: textScale,
            pagesPerSpread: layout.bookShowsTwoPages ? 2 : 1)
    }

    // MARK: Leitor

    private var reader: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                edgeButton(forward: false)
                pageArea
                    .frame(width: layout.bookWidth)
                edgeButton(forward: true)
            }
            Text(controller.positionLabel)
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .opacity(controller.chapterCount > 0 ? 1 : 0)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(controller.positionLabel)
                .accessibilityIdentifier("book-page-indicator")
        }
        // Abaixo do botão Voltar (a 96 pt a página ficava sob ele) e acima da pílula de ações.
        .padding(.top, 124)
        .padding(.bottom, 92)
    }

    private var pageArea: some View {
        ZStack {
            Rectangle().fill(paperColor)
            if let page = controller.page {
                WebView(page)
                    .webViewBackForwardNavigationGestures(.disabled)
                    .webViewMagnificationGestures(.disabled)
                    // A prévia de link do sistema carregaria o endereço de fora fora do decisor de navegação.
                    .webViewLinkPreviews(.disabled)
                    .opacity(controller.isSettling ? 0 : 1)
                    .accessibilityHidden(controller.isSettling)
            }
        }
        .clipShape(Theme.cardShape)
        .cardShadow()
        .overlay { BookPageInput { forward in controller.turn(forward: forward) } }
    }

    /// O papel do livro, igual ao fundo que a folha de estilo dá ao capítulo: com o livro escondido, a página não pisca.
    private var paperColor: Color {
        let paper = ThemeStore.shared.palette.tones(appearance).paper
        return Color(red: paper.red, green: paper.green, blue: paper.blue)
    }

    private func edgeButton(forward: Bool) -> some View {
        Button {
            controller.turn(forward: forward)
        } label: {
            Label(forward ? "Próxima página" : "Página anterior", systemImage: forward ? "chevron.right" : "chevron.left")
                .labelStyle(.iconOnly)
                .font(.title2)
                .frame(width: ReadingLayout.sideMargin)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tertiary)
        .disabled(!(forward ? controller.canGoForward : controller.canGoBack))
        .accessibilityIdentifier(forward ? "book-next-page" : "book-previous-page")
    }

    // MARK: Posição

    /// Abre o livro na posição guardada. Enquanto restaura, a sessão ignora as posições que chegarem (a primeira página do
    /// capítulo, antes de ele chegar à guardada); depois, cada página nova é gravada.
    private func open() async {
        var start: (chapter: Int, fraction: Double)?
        var token: ReadingPresentationToken?
        if let session {
            let presentation = session.readingPresentationToken(for: item.id)
            token = presentation
            if case .book(_, let chapter, let fraction)? = session.beginReadingRestore(token: presentation) {
                start = (chapter, fraction)
            }
            let itemID = item.id
            controller.onPositionChange = { chapter, fraction in
                guard session.restorationPhase == .ready else { return }
                session.recordReadingPosition(
                    .book(itemID: itemID, spineIndex: chapter, fraction: fraction), token: presentation)
            }
        }
        await controller.open(fileURL: fileURL, itemID: item.id, start: start, style: style)
        if let session, let token { _ = session.finishReadingRestore(token: token) }
    }
}

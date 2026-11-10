import MuralKit
import SwiftUI
import WebKit

/// Livro (EPUB) na página do cartão: uma página por vez em janela estreita e duas lado a lado em janela larga
/// (`ReadingLayout.bookShowsTwoPages`), no papel, na fonte e na entrelinha do menu "Aa" e no tamanho de texto da página (⌘= ⌘− ⌘0).
///
/// A página é conteúdo: papel com a forma e a sombra dos cartões, sem vidro. Os botões das bordas, as setas, o espaço e o
/// deslizar de dois dedos viram a página; a pílula de zoom diz o capítulo e a página. A posição (capítulo e fração) é
/// gravada a cada página e restaurada ao reabrir, com o livro escondido até chegar à página guardada. O sumário e a busca no texto
/// ficam no painel de leitura da direita (⌃⌘I, ⌘F), o mesmo do PDF.
struct BookDetailView: View {
    let item: BoardItem
    let fileURL: URL?
    let session: BoardWindowSession?

    @State private var controller = BookPageController()
    /// A ligação com o painel de leitura (sumário e busca); nasce quando o livro termina de abrir.
    @State private var bridge: BookReadingBridge?
    @Environment(ReadingTools.self) private var reading: ReadingTools?
    @Environment(\.readingLayout) private var layout
    @Environment(\.detailTextScale) private var textScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    /// Zoom da janela, só para publicar o capítulo e a página na pílula; `nil` nas prévias.
    @Environment(DetailZoomController.self) private var zoom: DetailZoomController?
    private var comfort = ReadingComfortPreference()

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
        .onDisappear {
            controller.stop()
            zoom?.progress.withdraw(owner: item.id)
            bridge?.detach()
            bridge = nil
        }
        .onChange(of: controller.chapterIndex) { bridge?.chapterDidChange() }
        .onChange(of: style) { _, style in controller.updateStyle(style) }
        .onChange(of: layout) { controller.relayout() }
        .onChange(of: progress, initial: true) { _, progress in
            if let progress { zoom?.progress.publish(progress, owner: item.id) } else { zoom?.progress.withdraw(owner: item.id) }
        }
    }

    private var appearance: PaletteAppearance { PaletteAppearance(colorScheme: colorScheme, contrast: contrast) }

    /// O papel e a tinta do livro: o do tema do mural, sépia ou escuro (menu "Aa" da pílula de zoom).
    private var paperLook: ReadingPaperLook {
        comfort.paper.look(themePaper: ThemeStore.shared.palette.tones(appearance).paper, appearance: appearance)
    }

    private var style: BookReaderStyle {
        BookReaderStyle(
            look: paperLook, fontDesign: comfort.bookFont.design, lineSpacing: comfort.bookLineSpacing.spacing, textScale: textScale,
            pagesPerSpread: layout.bookShowsTwoPages ? 2 : 1)
    }

    /// Capítulo e página que o leitor calcula, para a pílula de zoom; `nil` até o livro abrir.
    private var progress: ReadingProgressValue? {
        guard controller.phase == .reading, controller.chapterCount > 0 else { return nil }
        return .book(
            chapter: controller.chapterIndex + 1, chapters: controller.chapterCount, page: controller.pageIndex + 1,
            pages: controller.pageCount)
    }

    // MARK: Leitor

    /// O capítulo e a página moram na pílula de zoom (`DetailZoomPill`), não mais num rodapé daqui.
    private var reader: some View {
        HStack(spacing: 0) {
            edgeButton(forward: false)
            pageArea
                .frame(width: layout.bookWidth)
            edgeButton(forward: true)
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
        let paper = paperLook.paper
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
        // Só livro que abriu para leitura tem painel; a página pode ter sido fechada enquanto o zip abria.
        if let reading, controller.phase == .reading, !Task.isCancelled {
            let bridge = BookReadingBridge(controller: controller, tools: reading)
            bridge.attach()
            self.bridge = bridge
        }
    }
}

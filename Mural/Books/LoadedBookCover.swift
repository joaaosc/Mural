import MuralKit
import SwiftUI

/// A capa dura de um livro com a imagem carregada de onde ela estiver: o cartão do mural e as páginas do livro desenham por aqui.
/// A árvore é a mesma com ou sem imagem (`BookCoverView` põe a imagem por cima do tecido), então nada é recriado quando ela chega.
struct LoadedBookCover: View {
    enum Origin: Hashable {
        case editorial
        /// O arquivo `.epub` em `Items/`: a capa é a que o próprio livro declara.
        case file(URL)
    }

    let title: String
    var author: String?
    let origin: Origin
    var width: CGFloat
    var showsShadow = true

    /// O mesmo tamanho que o `ThumbnailView` pede (e que a exportação da capa do mural pré-carrega): sem ele, a miniatura do
    /// livro não achava o que já estava em cache.
    static let filePixelSize = 640

    @State private var image: CGImage?
    /// O arquivo não abriu e nem existe mais: o cartão avisa pela faixa de "arquivo não encontrado".
    @State private var isFileMissing = false

    private var fileRequest: ThumbnailRequest? {
        if case .file(let url) = origin { ThumbnailRequest(url: url, kind: .book, maxPixelSize: Self.filePixelSize) } else { nil }
    }

    var body: some View {
        // O cache primeiro: um cartão que reaparece (ou desenhado para a capa do mural) não passa por um quadro sem imagem.
        let cached = fileRequest.flatMap { ThumbnailCache.shared.cachedImage(for: $0) }
        let visible = fileRequest == nil ? nil : image ?? cached
        BookCoverView(
            title: title, author: author, cover: visible.map { Image(decorative: $0, scale: 1) }, width: width,
            showsShadow: showsShadow
        )
        .preference(key: CardTargetMissingKey.self, value: isFileMissing)
        .task(id: origin) { await load() }
    }

    private func load() async {
        image = nil
        isFileMissing = false
        switch origin {
        case .editorial: return
        case .file(let url):
            guard let request = fileRequest else { return }
            let loaded = await ThumbnailCache.shared.image(for: request)
            guard !Task.isCancelled else { return }
            image = loaded
            // Sem imagem não quer dizer sem arquivo: livro sem capa declarada só mostra o tecido.
            isFileMissing = image == nil && !FileManager.default.fileExists(atPath: url.path)
        }
    }
}

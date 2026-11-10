import SwiftUI

/// A capa dura de um livro da loja: desenha na hora (com o tecido) e põe a imagem por cima quando ela chega.
struct RemoteBookCover: View {
    enum Size { case thumbnail, large }

    let book: BookSearchResult
    let size: Size
    var width: CGFloat
    var showsShadow = true
    var fetcher: any MusicArtworkFetching = SystemMusicArtworkFetcher()

    @State private var image: CGImage?

    private var url: URL? { size == .large ? book.coverURL : book.thumbnailURL }

    var body: some View {
        BookCoverView(
            title: book.title, author: book.author, cover: image.map { Image(decorative: $0, scale: 1) }, width: width,
            showsShadow: showsShadow
        )
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            // A imagem do livro anterior não pode ficar sob o título do novo enquanto a nova não chega.
            image = BookCoverLoader.cached(url)
            if image == nil { image = await BookCoverLoader.load(url, using: fetcher) }
        }
    }
}

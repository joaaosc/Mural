import Foundation
import Testing

@testable import Mural

@Suite("Endereços de capa e de página de livro")
struct BookCoverURLTests {
    private let thumbnail = URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Publication/v4/b8/Dom_Casmurro.jpg/100x100bb.jpg")!

    @Test("o sufixo de tamanho é trocado só no último trecho do caminho")
    func suffixSwapped() throws {
        let urls = BookSearchDecoder.coverURLs(thumbnail: thumbnail)
        #expect(urls.thumbnail == thumbnail)
        #expect(
            urls.cover?.absoluteString
                == "https://is1-ssl.mzstatic.com/image/thumb/Publication/v4/b8/Dom_Casmurro.jpg/600x600bb.jpg")
    }

    @Test("sem o sufixo no último trecho, a capa grande é a própria miniatura")
    func suffixAbsent() throws {
        for text in [
            "https://is1-ssl.mzstatic.com/image/capa.jpg", "https://is1-ssl.mzstatic.com/100x100bb/capa.jpg",
        ] {
            let url = try #require(URL(string: text))
            let urls = BookSearchDecoder.coverURLs(thumbnail: url)
            #expect(urls.thumbnail == url)
            #expect(urls.cover == url)
        }
    }

    @Test("capa que não é https em mzstatic.com não vira capa nenhuma")
    func foreignCoverRejected() throws {
        let bad = [
            "http://is1-ssl.mzstatic.com/a/100x100bb.jpg", "https://exemplo.test/a/100x100bb.jpg",
            "https://mzstatic.com.evil.test/a/100x100bb.jpg", "https://evilmzstatic.com/a/100x100bb.jpg",
            "https://mzstatic.com@evil.test/a/100x100bb.jpg", "https://user:senha@is1-ssl.mzstatic.com/a/100x100bb.jpg",
            "https://is1-ssl.mzstatic.com:8443/a/100x100bb.jpg", "ftp://is1-ssl.mzstatic.com/a/100x100bb.jpg",
            "file:///a/100x100bb.jpg", "https://192.168.0.1/a/100x100bb.jpg",
        ]
        for text in bad {
            let url = try #require(URL(string: text))
            #expect(!BookSearchDecoder.isStoreArtworkURL(url), "\(text)")
            let urls = BookSearchDecoder.coverURLs(thumbnail: url)
            #expect(urls.thumbnail == nil && urls.cover == nil, "\(text)")
        }
        let none = BookSearchDecoder.coverURLs(thumbnail: nil)
        #expect(none.thumbnail == nil && none.cover == nil)
    }

    @Test("mzstatic.com e subdomínios, em qualquer caixa, servem")
    func allowedHosts() throws {
        for text in ["https://mzstatic.com/a.jpg", "https://IS1-SSL.MZSTATIC.COM/a.jpg", "https://is5-ssl.mzstatic.com/a.jpg"] {
            #expect(BookSearchDecoder.isStoreArtworkURL(try #require(URL(string: text))), "\(text)")
        }
    }

    @Test("capa de outro site no resultado: o livro fica, sem capa")
    func foreignCoverInResult() throws {
        let json = #"""
            {"results":[{"trackId":9,"trackName":"Capa estranha","trackViewUrl":"https://books.apple.com/br/book/x/id9","artworkUrl100":"https://evil.test/a/100x100bb.jpg"}]}
            """#
        let book = try #require(BookSearchDecoder.decode(Data(json.utf8)).first)
        #expect(book.thumbnailURL == nil)
        #expect(book.coverURL == nil)
    }

    @Test("a página do livro só vale em https no host books.apple.com")
    func booksStoreURL() throws {
        #expect(BookSearchDecoder.isBooksStoreURL(try #require(URL(string: "https://books.apple.com/br/book/x/id1?uo=4"))))
        #expect(BookSearchDecoder.isBooksStoreURL(try #require(URL(string: "HTTPS://BOOKS.APPLE.COM/br/book/x/id1"))))
        for text in [
            "http://books.apple.com/x", "https://apple.com/x", "https://music.apple.com/x", "https://books.apple.com.evil.test/x",
            "https://books.apple.com@evil.test/x", "https://u:p@books.apple.com/x", "itms-books://books.apple.com/x",
        ] {
            #expect(!BookSearchDecoder.isBooksStoreURL(try #require(URL(string: text))), "\(text)")
        }
    }
}

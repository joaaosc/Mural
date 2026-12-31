import Foundation
import Testing

@testable import Mural

@Suite("Endereços de capa e de página de livro")
struct BookCoverURLTests {
    @Test("A busca ignora capas da loja e de outros sites, mesmo com uma sinopse")
    func ignoresArtwork() throws {
        let base = #"{"trackId":9,"trackName":"Livro","trackViewUrl":"https://books.apple.com/br/book/x/id9"}"#
        let expected = try BookSearchDecoder.decode(Data(#"{"results":[\#(base)]}"#.utf8))
        #expect(expected.count == 1)
        for host in ["is1-ssl.mzstatic.com", "evil.test"] {
            let json = #"""
                {"results":[{"trackId":9,"trackName":"Livro","trackViewUrl":"https://books.apple.com/br/book/x/id9","artworkUrl100":"https://\#(host)/100x100bb.jpg","description":"Sinopse"}]}
                """#
            #expect(try BookSearchDecoder.decode(Data(json.utf8)) == expected)
        }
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

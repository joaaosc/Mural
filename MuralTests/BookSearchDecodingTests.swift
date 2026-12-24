import Foundation
import Testing

@testable import Mural

@Suite("BookSearchDecoder")
struct BookSearchDecodingTests {
    /// Um resultado no formato que a loja devolveu de fato (campos extras incluídos).
    private static let dom = #"""
        {"artistIds":[141682945],"formattedPrice":"Grátis","artistId":141682945,"genres":["Ficção literária","Livros","Ficção e literatura"],"kind":"ebook","currency":"BRL","description":"Uma das maiores obras da literatura brasileira.","artistViewUrl":"https://books.apple.com/br/artist/machado-de-assis/141682945?uo=4","trackViewUrl":"https://books.apple.com/br/book/dom-casmurro/id548161153?uo=4","artworkUrl60":"https://is1-ssl.mzstatic.com/image/thumb/Publication/v4/b8/Dom_Casmurro.jpg/60x60bb.jpg","artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/Publication/v4/b8/Dom_Casmurro.jpg/100x100bb.jpg","trackName":"Dom Casmurro","trackId":548161153,"releaseDate":"2012-07-25T07:00:00Z","artistName":"Machado de Assis","price":0.00,"averageUserRating":4.5}
        """#

    private func response(_ results: String...) -> Data {
        Data(#"{"resultCount":\#(results.count),"results":[\#(results.joined(separator: ","))]}"#.utf8)
    }

    @Test("resultado completo: todos os campos, capa grande, gênero genérico fora")
    func completeResult() throws {
        let books = try BookSearchDecoder.decode(response(Self.dom))
        let book = try #require(books.first)
        #expect(books.count == 1)
        #expect(book.id == "548161153")
        #expect(book.storeID == 548_161_153)
        #expect(book.source == .appleBooks)
        #expect(book.title == "Dom Casmurro")
        #expect(book.author == "Machado de Assis")
        #expect(book.storeURL.absoluteString == "https://books.apple.com/br/book/dom-casmurro/id548161153?uo=4")
        #expect(book.thumbnailURL?.lastPathComponent == "100x100bb.jpg")
        #expect(book.coverURL?.lastPathComponent == "600x600bb.jpg")
        #expect(book.coverURL?.host == "is1-ssl.mzstatic.com")
        #expect(book.summary == "Uma das maiores obras da literatura brasileira.")
        #expect(book.genres == ["Ficção literária", "Ficção e literatura"])
        #expect(book.releaseYear == 2012)
    }

    @Test("sem capa, sem autor e sem descrição: o livro fica, os campos vêm vazios")
    func withoutCover() throws {
        let book = try #require(
            BookSearchDecoder.decode(
                response(#"{"trackId":7,"trackName":"Sem Capa","trackViewUrl":"https://books.apple.com/br/book/sem-capa/id7"}"#)
            ).first)
        #expect(book.title == "Sem Capa")
        #expect(book.author == nil)
        #expect(book.thumbnailURL == nil)
        #expect(book.coverURL == nil)
        #expect(book.summary == nil)
        #expect(book.genres.isEmpty)
        #expect(book.releaseYear == nil)
    }

    @Test("trackViewUrl de outro site, sem https ou de host parecido é descartado")
    func foreignStoreLinkDiscarded() throws {
        let bad = [
            "https://example.com/book/id1", "http://books.apple.com/br/book/x/id2", "https://books.apple.com.evil.test/br/book/x/id3",
            "https://evilbooks.apple.com@evil.test/x", "https://books.apple.com:8443/br/book/x/id4", "javascript:alert(1)", "",
        ]
        let results = bad.enumerated().map { index, link in
            #"{"trackId":\#(index + 10),"trackName":"Falso \#(index)","trackViewUrl":"\#(link)"}"#
        }
        let all = (results + [Self.dom]).joined(separator: ",")
        let books = try BookSearchDecoder.decode(Data(#"{"results":[\#(all)]}"#.utf8))
        #expect(books.map(\.storeID) == [548_161_153])
    }

    @Test("a descrição perde as marcas HTML e ganha as entidades decifradas")
    func htmlRemoved() {
        let html = "<p><b>Dom</b> Casmurro</p><br />Um &amp; outro&#xa0;livro, &#39;aspas&#39; &lt;b&gt; &foo; &#xD800;"
        #expect(BookSearchDecoder.plainText(fromHTML: html) == "Dom Casmurro Um & outro livro, 'aspas' <b> &foo;")
    }

    @Test("a descrição do resultado sai em texto puro e cortada no limite")
    func descriptionInResult() throws {
        let long = String(repeating: "palavra ", count: 400)
        let json =
            #"{"trackId":5,"trackName":"Longo","trackViewUrl":"https://books.apple.com/br/book/longo/id5","description":"<i>Olá</i> \#(long)"}"#
        let summary = try #require(BookSearchDecoder.decode(response(json)).first?.summary)
        #expect(summary.hasPrefix("Olá palavra"))
        #expect(!summary.contains("<"))
        #expect(summary.count <= 1_000)
    }

    @Test("resultado quebrado no meio não derruba os outros")
    func brokenResultKeepsOthers() throws {
        let books = try BookSearchDecoder.decode(
            response(
                Self.dom,
                #"{"trackName":"Sem id","trackViewUrl":"https://books.apple.com/br/book/x/id1"}"#,
                "7",
                "null",
                #"{"trackId":"texto","trackName":"Id errado","trackViewUrl":"https://books.apple.com/br/book/x/id2"}"#,
                #"{"trackId":3,"trackName":"   ","trackViewUrl":"https://books.apple.com/br/book/x/id3"}"#,
                #"{"trackId":4,"trackName":"Campos tortos","trackViewUrl":"https://books.apple.com/br/book/x/id4","genres":"Romance","releaseDate":2020,"artworkUrl100":5,"description":["a"],"artistName":null}"#
            ))
        #expect(books.map(\.storeID) == [548_161_153, 4])
        let crooked = try #require(books.last)
        #expect(crooked.genres.isEmpty)
        #expect(crooked.releaseYear == nil)
        #expect(crooked.thumbnailURL == nil)
        #expect(crooked.summary == nil)
        #expect(crooked.author == nil)
    }

    @Test("resposta vazia dá lista vazia; corpo que não é a lista da loja é ilegível")
    func emptyAndUnreadable() throws {
        #expect(try BookSearchDecoder.decode(Data(#"{"resultCount":0,"results":[]}"#.utf8)).isEmpty)
        for body in ["", "não é json", "[]", #"{"resultCount":0}"#, #"{"results":"x"}"#, #"{"results":{"a":1}}"#] {
            #expect(throws: BookSearchError.unreadable) { try BookSearchDecoder.decode(Data(body.utf8)) }
        }
    }

    @Test("uma resposta que ignora o limite é cortada em 50 livros")
    func resultCap() throws {
        let many = (1...120).map {
            #"{"trackId":\#($0),"trackName":"L\#($0)","trackViewUrl":"https://books.apple.com/br/book/l/id\#($0)"}"#
        }
        let books = try BookSearchDecoder.decode(Data(#"{"results":[\#(many.joined(separator: ","))]}"#.utf8))
        #expect(books.count == BookSearchDecoder.maximumResults)
        #expect(books.first?.storeID == 1)
    }
}

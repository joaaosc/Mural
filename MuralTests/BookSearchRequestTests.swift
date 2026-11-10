import Foundation
import Testing

@testable import Mural

@Suite("ITunesBookSearch pedido")
struct BookSearchRequestTests {
    private func items(_ url: URL?) throws -> [String: String] {
        let components = try #require(url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        return Dictionary(
            uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    @Test("endereço fixo: https, host e caminho da loja, e os parâmetros do pedido")
    func fixedParts() throws {
        let url = try #require(ITunesBookSearch.url(term: "dom casmurro", region: "BR"))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "itunes.apple.com")
        #expect(components.path == "/search")
        #expect(components.user == nil && components.port == nil)
        let values = try items(url)
        #expect(values["media"] == "ebook")
        #expect(values["entity"] == "ebook")
        #expect(values["limit"] == "25")
        #expect(values["country"] == "br")
        #expect(values["term"] == "dom casmurro")
        #expect(values.count == 5)
    }

    @Test("termo com espaço, acento e & vai em porcentagem e volta igual")
    func termIsEncoded() throws {
        let term = "guerra & paz é +1=2 #3"
        let url = try #require(ITunesBookSearch.url(term: term, region: "br"))
        #expect(try items(url)["term"] == term)
        let text = url.absoluteString
        #expect(text.hasSuffix("term=guerra%20%26%20paz%20%C3%A9%20%2B1%3D2%20%233"))
        #expect(text.filter { $0 == "&" }.count == 4)
    }

    @Test("o termo não muda o host nem acrescenta parâmetros")
    func termCannotInject() throws {
        for term in ["x&country=us&limit=500", "@evil.test/", "../../etc#frag", "x\ny", "https://evil.test"] {
            let url = try #require(ITunesBookSearch.url(term: term, region: "br"))
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(components.host == "itunes.apple.com")
            #expect(components.path == "/search")
            #expect(components.fragment == nil)
            let values = try items(url)
            #expect(values.count == 5)
            #expect(values["country"] == "br")
            #expect(values["limit"] == "25")
            #expect(values["term"] == term)
        }
    }

    @Test("país: duas letras em minúsculas, o resto vira us")
    func country() throws {
        #expect(ITunesBookSearch.country(for: "BR") == "br")
        #expect(ITunesBookSearch.country(for: "pt") == "pt")
        for other in [nil, "", "419", "b1", "bra", "é", "B R"] {
            #expect(ITunesBookSearch.country(for: other) == "us")
        }
        #expect(try items(ITunesBookSearch.url(term: "a b", region: "419"))["country"] == "us")
    }

    @Test("consulta vazia não gera endereço; a longa é cortada")
    func emptyAndLong() throws {
        #expect(ITunesBookSearch.url(term: "", region: "br") == nil)
        #expect(ITunesBookSearch.url(term: " \n ", region: "br") == nil)
        let url = try #require(ITunesBookSearch.url(term: String(repeating: "ab ", count: 200), region: "br"))
        #expect(try items(url)["term"]?.count == ITunesBookSearch.maximumTermLength)
    }
}

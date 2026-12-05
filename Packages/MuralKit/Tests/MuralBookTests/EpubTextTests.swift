import Foundation
import Testing

@testable import MuralBook

struct EpubTextTests {
    private func text(_ xhtml: String) -> String { EpubText(xhtml: Data(xhtml.utf8)).text }

    @Test func textoSemMarcasScriptNemEstilo() {
        let xhtml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <html xmlns="http://www.w3.org/1999/xhtml">
              <head><title>Título do arquivo</title><style>p { color: red; }</style></head>
              <body>
                <h1>Capítulo   Um</h1>
                <p>Era uma vez
                   um <em>livro</em> de   teste.</p>
                <script type="text/javascript">alert("não aparece");</script>
                <p>Segundo <style>.x{}</style>parágrafo.</p>
              </body>
            </html>
            """
        let result = EpubText(xhtml: Data(xhtml.utf8))
        #expect(result.text == "Capítulo Um Era uma vez um livro de teste. Segundo parágrafo.")
        #expect(!result.isTruncated)
    }

    @Test func blocosSeparamPalavrasEMarcasEmLinhaNao() {
        #expect(text("<html><body><p>um</p><p>dois</p><ul><li>três</li><li>quatro</li></ul></body></html>") == "um dois três quatro")
        // Letra capitular em `span` e negrito no meio da palavra não a partem.
        #expect(text(#"<html><body><p><span class="cap">C</span>apital <b>Mu</b>ral</p></body></html>"#) == "Capital Mural")
    }

    @Test func entidadesPredefinidasECDATASaoDecodificadas() {
        #expect(text("<html><body><p>a &amp; b &lt; c &#233; &#xE9;</p></body></html>") == "a & b < c é é")
        #expect(text("<html><body><p><![CDATA[<não é marca>]]> fim</p></body></html>") == "<não é marca> fim")
    }

    @Test func comentariosNaoViramTexto() {
        #expect(text("<html><body><p>antes<!-- escondido --> depois</p></body></html>") == "antes depois")
    }

    @Test func capituloAcimaDoTetoDeMarcacaoNaoEhExtraido() throws {
        // CRC errado de propósito: se a entrada fosse extraída, o zip a recusaria. O teto vale pelo tamanho declarado.
        var big = ZipBuilder.stored("cap.xhtml", String(repeating: "x", count: XMLParsing.maxBytes + 1))
        big.crc = 0
        let archive = try ZipArchive(data: ZipBuilder([big]).build())
        let result = try EpubText(path: "cap.xhtml", in: archive)
        #expect(result.text.isEmpty)
        #expect(result.isTruncated)
    }

    // MARK: Modo tolerante

    @Test func htmlQueNaoEhXMLCaiNoModoTolerante() {
        // `&nbsp;` sem DTD, `<br>` e `<p>` sem fechar: o `XMLParser` recusa, o modo tolerante só tira as marcas.
        let html = """
            <!DOCTYPE html>
            <html><head><title>T</title><script>var x = "<p>não</p>";</script></head>
            <body><p>Linha um<br>linha&nbsp;dois &mdash; &#8212; &amp; fim
            <p>Outro <b>parágrafo</p><style>.a > b { }</style>
            <!-- comentário --> final</body></html>
            """
        #expect(text(html) == "T Linha um linha dois — — & fim Outro parágrafo final")
    }

    @Test func scriptEStyleAutofechadosPreservamTextoSeguinte() {
        let html = #"<body><script src="cap.js"/> antes<br>depois <style type="text/css"/> fim&nbsp; do capítulo</body>"#
        #expect(text(html) == "antes depois fim do capítulo")
    }

    @Test func menorQueSoltoNoModoTolerante() {
        // Sem marca fechada o XML falha; "a < b" não pode engolir o texto até o próximo `>`.
        #expect(text("<p>se a < b e c > d então<br>vale") == "se a < b e c > d então vale")
    }

    @Test func scriptSemFechamentoEngoleOResto() {
        #expect(text("<p>antes</p><script>var a = 1; <p>depois</p>") == "antes")
    }

    @Test func atributoComMaiorQueNaoFechaAMarca() {
        #expect(text(#"<p title="a > b">texto<br>mais</p>"#) == "texto mais")
    }

    @Test func entidadeDesconhecidaOuSemPontoEVirgulaFicaComoEsta() {
        #expect(text("<p>a &inexistente; b & c<br></p>") == "a &inexistente; b & c")
    }

    // MARK: Teto

    @Test func textoAcimaDeDoisMebibytesEhCortado() {
        let words = String(repeating: "palavra ", count: 400_000)  // 3,2 MB
        let result = EpubText(xhtml: Data("<html><body><p>\(words)</p></body></html>".utf8))
        #expect(result.isTruncated)
        #expect(result.text.utf8.count <= EpubText.maxTextBytes)
        #expect(result.text.utf8.count > EpubText.maxTextBytes - 16)
        #expect(result.text.hasPrefix("palavra palavra"))
    }

    @Test func textoAcimaDeDoisMebibytesNoModoTolerante() {
        let words = String(repeating: "palavra ", count: 400_000)
        let result = EpubText(xhtml: Data("<body><p>\(words)&nbsp;<br>".utf8))
        #expect(result.isTruncated)
        #expect(result.text.utf8.count <= EpubText.maxTextBytes)
    }

    @Test func marcacaoAcimaDeQuatroMebibytesEhCortada() {
        let markup = Data(("<html><body>" + String(repeating: "<p>x</p>", count: 700_000)).utf8)  // ~5,6 MB
        #expect(markup.count > XMLParsing.maxBytes)
        let result = EpubText(xhtml: markup)
        #expect(result.isTruncated)
        #expect(result.text.utf8.count <= EpubText.maxTextBytes)
        #expect(result.text.hasPrefix("x x x"))
    }

    @Test func capituloCurtoNaoEhMarcadoComoCortado() {
        #expect(!EpubText(xhtml: Data("<p>curto</p>".utf8)).isTruncated)
        #expect(EpubText(xhtml: Data()).text.isEmpty)
    }

    @Test func entidadesInternasNaoSaoExpandidas() {
        // Bilhão de risadas: o modo estrito recusa o documento e o tolerante não expande entidades próprias.
        let laughs = """
            <!DOCTYPE p [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">]>
            <p>&b;&b;&b;</p>
            """
        #expect(text(laughs).count < 100)
    }

    // MARK: Pelo zip

    @Test func lerPeloZipUsaOCaminhoDoCapitulo() throws {
        let archive = try EpubFixture.archive(EpubFixture.epub3Files())
        #expect(try EpubText(path: "OEBPS/Text/cap 1.xhtml", in: archive).text == "Um")
        #expect(throws: ZipError.entryNotFound("OEBPS/Text/ausente.xhtml")) {
            try EpubText(path: "OEBPS/Text/ausente.xhtml", in: archive)
        }
    }
}

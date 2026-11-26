import Foundation
import Testing

@testable import MuralEditorKit

/// O texto com a seleção marcada: `‹` e `›` nas pontas de uma seleção, `‸` no cursor. Assim cada caso lê como o campo de texto.
private func parse(_ marked: String) -> (text: String, selection: Range<Int>) {
    var text = ""
    var lower: Int?
    var upper: Int?
    for character in marked {
        switch character {
        case "‸":
            lower = text.utf16.count
            upper = lower
        case "‹": lower = text.utf16.count
        case "›": upper = text.utf16.count
        default: text.append(character)
        }
    }
    let end = text.utf16.count
    return (text, (lower ?? end)..<(upper ?? lower ?? end))
}

private func mark(_ edit: MarkdownEdit) -> String {
    var units = Array(edit.text.utf16)
    if edit.selection.isEmpty {
        units.insert(contentsOf: "‸".utf16, at: edit.selection.lowerBound)
    } else {
        units.insert(contentsOf: "›".utf16, at: edit.selection.upperBound)
        units.insert(contentsOf: "‹".utf16, at: edit.selection.lowerBound)
    }
    return String(decoding: units, as: UTF16.self)
}

private func format(_ marked: String, _ command: MarkdownCommand) -> String? {
    let (text, selection) = parse(marked)
    return MarkdownFormatter.apply(command, to: text, selection: selection).map(mark)
}

private func state(_ marked: String) -> MarkdownFormattingState {
    let (text, selection) = parse(marked)
    return MarkdownFormatter.state(of: text, selection: selection)
}

@Suite("Formatação do Markdown no editor")
struct MarkdownFormatterTests {
    // MARK: Ênfases

    @Test(
        "Negrito e itálico aplicam, alternam e convivem como no ⌘B e no ⌘I de um editor",
        arguments: [
            (MarkdownInlineStyle.bold, "‹abc›", "**‹abc›**"),
            (.bold, "**‹abc›**", "‹abc›"),
            (.bold, "‹**abc**›", "‹abc›"),
            (.italic, "‹abc›", "*‹abc›*"),
            (.italic, "*‹abc›*", "‹abc›"),
            (.italic, "**‹abc›**", "***‹abc›***"),
            (.bold, "***‹abc›***", "*‹abc›*"),
            (.italic, "***‹abc›***", "**‹abc›**"),
            (.bold, "um ‹dois› três", "um **‹dois›** três"),
            (.bold, "‹ação›", "**‹ação›**"),
            (.bold, "‹🎉 festa›", "**‹🎉 festa›**"),
            (.bold, "x ‸ y", "x **‸** y"),
            (.bold, "x **‸** y", "x ‸ y"),
            (.italic, "‸", "*‸*"),
            (.bold, "**ne‸grito**", "ne‸grito"),
            (.italic, "**a *b‸* c**", "**a b‸ c**"),
            (.bold, "‹abc ›def", "**‹abc›** def"),
        ] as [(MarkdownInlineStyle, String, String)])
    func emphasis(style: MarkdownInlineStyle, input: String, expected: String) {
        #expect(format(input, .inline(style)) == expected)
    }

    @Test(
        "Tachado, código e marca-texto envolvem a seleção e saem com o cursor dentro",
        arguments: [
            (MarkdownInlineStyle.strikethrough, "‹feito›", "~~‹feito›~~"),
            (.strikethrough, "~~fe‸ito~~", "fe‸ito"),
            (.code, "use ‹let x›", "use `‹let x›`"),
            (.code, "`a‸b` e", "a‸b e"),
            (.highlight, "‹importante›", "==‹importante›=="),
            (.highlight, "==‹importante›==", "‹importante›"),
        ] as [(MarkdownInlineStyle, String, String)])
    func otherInlineStyles(style: MarkdownInlineStyle, input: String, expected: String) {
        #expect(format(input, .inline(style)) == expected)
    }

    @Test("Várias linhas: cada item ganha a ênfase no próprio texto, sem quebrar os marcadores de lista")
    func emphasisAcrossLines() {
        #expect(format("‹- um\n- dois›", .inline(.bold)) == "- **‹um**\n- **dois›**")
        #expect(format("- **‹um**\n- **dois›**", .inline(.bold)) == "- ‹um\n- dois›")
    }

    @Test("Linhas de cartões e imagens e blocos de código não ganham ênfase")
    func protectedLines() throws {
        let card = "![Abbey Road](mural-card:\(UUID().uuidString))"
        let result = try #require(format("‹ola\n\(card)›", .inline(.italic)))
        #expect(result.replacing("‹", with: "").replacing("›", with: "") == "*ola*\n\(card)")
        #expect(format("‹\(card)›", .inline(.bold)) == nil)
        #expect(format("```\n‹code›\n```", .inline(.bold)) == nil)
    }

    // MARK: Parágrafo

    @Test(
        "Títulos, corpo e citação trocam o marcador da linha e alternam",
        arguments: [
            (MarkdownParagraphStyle.heading1, "‸Título", "# ‸Título"),
            (.heading1, "# ‸Título", "‸Título"),
            (.heading2, "# Ti‸tulo", "## Ti‸tulo"),
            (.heading3, "- it‸em", "### it‸em"),
            (.body, "- [ ] it‸em", "it‸em"),
            (.heading1, "‸", "# ‸"),
            (.quote, "‹um\n\ndois›", "‹> um\n>\n> dois›"),
            (.quote, "‹> um\n>\n> dois›", "‹um\n\ndois›"),
        ] as [(MarkdownParagraphStyle, String, String)])
    func paragraph(style: MarkdownParagraphStyle, input: String, expected: String) {
        #expect(format(input, .paragraph(style)) == expected)
    }

    // Uma linha só de espaços (ou tabs) sozinha é o alvo da citação: o marcador entra no lugar dos espaços e fica à espera do texto.
    // Antes, a linha era trocada duas vezes (a segunda com posições velhas): derrubava o app no fim do texto e comia a quebra no meio.
    @Test("Citação numa linha só de espaços, no fim do texto, vira o marcador à espera do texto")
    func quoteOnWhitespaceOnlyLineAtEnd() {
        #expect(format("abc\n   ‸", .paragraph(.quote)) == "abc\n> ‸")
    }

    @Test("Citação numa linha só de espaços ou tabs, no meio do texto, deixa a quebra e o texto de baixo intactos")
    func quoteOnWhitespaceOnlyLineInMiddle() {
        #expect(format("abc\n   ‸\ndef", .paragraph(.quote)) == "abc\n> ‸\ndef")
        #expect(format("abc\n\t\t‸\ndef", .paragraph(.quote)) == "abc\n> ‸\ndef")
    }

    @Test("Citação numa linha vazia no fim do texto põe um marcador só")
    func quoteOnEmptyLineAtEnd() {
        #expect(format("abc\n‸", .paragraph(.quote)) == "abc\n> ‸")
    }

    @Test("Corpo numa linha sem marcador não muda nada")
    func bodyOnPlainLine() {
        #expect(format("te‸xto", .paragraph(.body)) == nil)
    }

    // MARK: Bloco de código

    @Test(
        "O bloco de código cerca as linhas, abre vazio com o cursor dentro e sai com o cursor dentro dele",
        arguments: [
            ("a\n‸\nb", "a\n```\n‸\n```\nb"),
            ("let ‸x = 1", "```\nlet ‸x = 1\n```"),
            ("‹um\ndois›", "```\n‹um\ndois›\n```"),
            ("```\nlet ‸x\n```", "let ‸x"),
            ("```\nco‸de", "co‸de"),
            ("```\n‸\n```", "‸"),
            ("texto‸", "```\ntexto‸\n```"),
        ])
    func codeBlock(input: String, expected: String) {
        #expect(format(input, .paragraph(.code)) == expected)
    }

    @Test("Outro estilo dentro de um bloco de código tira as cercas e aplica o estilo, numa ação só")
    func styleInsideCodeBlock() {
        #expect(format("```\nti‸tulo\n```", .paragraph(.heading1)) == "# ti‸tulo")
        #expect(format("```\nti‸tulo\n```", .paragraph(.body)) == "ti‸tulo")
        #expect(format("```\nlei‸te\n```", .list(.bullet)) == "- lei‸te")
    }

    // MARK: Listas

    @Test(
        "Listas trocam o marcador, numeram e alternam",
        arguments: [
            (MarkdownListStyle.bullet, "‹ovos\nleite›", "‹- ovos\n- leite›"),
            (.bullet, "‹- ovos\n- leite›", "‹ovos\nleite›"),
            (.numbered, "‹a\nb\nc›", "‹1. a\n2. b\n3. c›"),
            (.numbered, "‹1. a\n2. b›", "‹a\nb›"),
            (.task, "- ‸comprar", "- [ ] ‸comprar"),
            (.bullet, "- [x] ‸feito", "- ‸feito"),
            (.bullet, "‸", "- ‸"),
            (.numbered, "‹a\n  - b\nc›", "‹1. a\n  1. b\n2. c›"),
        ] as [(MarkdownListStyle, String, String)])
    func lists(style: MarkdownListStyle, input: String, expected: String) {
        #expect(format(input, .list(style)) == expected)
    }

    // MARK: Enter e Tab

    @Test(
        "Enter continua a lista e a citação; num item vazio, sai dela",
        arguments: [
            ("- leite‸", "- leite\n- ‸"),
            ("- [x] feito‸", "- [x] feito\n- [ ] ‸"),
            ("3. c‸", "3. c\n4. ‸"),
            ("  - sub‸", "  - sub\n  - ‸"),
            ("> citação‸", "> citação\n> ‸"),
            ("- a\n- ‸", "- a\n‸"),
            ("- ab‸cd", "- ab\n- ‸cd"),
        ])
    func continuesBlock(input: String, expected: String) {
        let (text, selection) = parse(input)
        #expect(MarkdownFormatter.continueBlock(in: text, selection: selection).map(mark) == expected)
    }

    @Test("Enter fora de lista, no meio do marcador ou num bloco de código fica com o campo")
    func plainNewline() {
        for input in ["texto‸", "-‸ a", "```\n- a‸\n```", "‹- a›"] {
            let (text, selection) = parse(input)
            #expect(MarkdownFormatter.continueBlock(in: text, selection: selection) == nil, "\(input)")
        }
    }

    @Test("Tab e ⇧Tab mudam o nível do item; sem para onde ir, a tecla não muda nada; fora de lista, fica com o campo")
    func indentation() {
        func indent(_ input: String, outdent: Bool) -> String? {
            let (text, selection) = parse(input)
            return MarkdownFormatter.indent(in: text, selection: selection, outdent: outdent).map(mark)
        }
        #expect(indent("- a\n- b‸", outdent: false) == "- a\n  - b‸")
        #expect(indent("1. a\n2. b‸", outdent: false) == "1. a\n   2. b‸")
        #expect(indent("- a‸", outdent: false) == "- a‸")
        #expect(indent("- a\n  - b‸", outdent: true) == "- a\n- b‸")
        #expect(indent("- a‸", outdent: true) == "- a‸")
        #expect(indent("texto‸", outdent: false) == nil)
    }

    // MARK: Blocos inseridos e link

    @Test("Linha divisória e tabela entram num bloco próprio, separado por linhas em branco")
    func insertedBlocks() {
        #expect(format("texto‸", .divider) == "texto\n\n---\n\n‸")
        #expect(format("a\n‸\nb", .divider) == "a\n\n---\n\n‸b")
        #expect(
            format("‸", .table)
                == "| ‹Coluna 1› | Coluna 2 |\n| --- | --- |\n| Célula | Célula |\n| Célula | Célula |\n\n")
    }

    @Test("Link: a seleção vira o texto do link; sem seleção, o nome do site; endereços que fechariam o link são escapados")
    func link() throws {
        let apple = try #require(URL(string: "https://www.apple.com"))
        #expect(format("ver ‹Apple› hoje", .link(apple)) == "ver [Apple](https://www.apple.com)‸ hoje")
        let mac = try #require(URL(string: "https://www.apple.com/br/mac"))
        #expect(format("‸", .link(mac)) == "[apple.com](https://www.apple.com/br/mac)‸")
        let wiki = try #require(URL(string: "https://en.wikipedia.org/wiki/Foo_(bar)"))
        #expect(format("‹Foo›", .link(wiki)) == "[Foo](https://en.wikipedia.org/wiki/Foo_%28bar%29)‸")
        #expect(format("‹a [b]›", .link(apple)) == "[a \\[b\\]](https://www.apple.com)‸")
        #expect(format("‹a\nb›", .link(apple)) == nil)
        // Cursor vazio numa imagem/cartão embutido ou dentro de uma cerca não pode receber o link: quebraria a linha ou viraria texto literal.
        #expect(format("![Abbey Road](mural-card:\(UUID().uuidString))‸", .link(apple)) == nil)
        #expect(format("![Abbey ‸Road](mural-card:\(UUID().uuidString))", .link(apple)) == nil)
        #expect(format("```\nco‸de\n```", .link(apple)) == nil)
        for hostile in ["file:///etc/passwd", "javascript:alert(1)"] {
            #expect(format("‹x›", .link(try #require(URL(string: hostile)))) == nil, "\(hostile)")
        }
        let (text, selection) = parse("ver ‹Apple›")
        #expect(MarkdownFormatter.wrapsSelectionInLink(text, selection: selection))
        #expect(!MarkdownFormatter.wrapsSelectionInLink(text, selection: 0..<0))
    }

    // MARK: Estado da barra

    @Test("O estado acende o que vale na seleção, e o código esconde os outros marcadores")
    func formattingState() {
        #expect(state("**ne‸grito**").inline == [.bold])
        #expect(state("***a‸***").inline == [.bold, .italic])
        #expect(state("# Tí‸tulo").paragraph == .heading1)
        #expect(state("- [ ] ta‸refa").list == .task)
        #expect(state("1. a‸").list == .numbered)
        #expect(state("```\nco‸de\n```").paragraph == .code)
        #expect(state("*a* ‸b").inline.isEmpty)
        #expect(state("`a **b‸** c`").inline == [.code])
        #expect(state("‹==sim== e ==sim==›").inline.isEmpty)
        #expect(state("==s‹i›m==").inline == [.highlight])
    }

    @Test("O campo mostra em mono o código e em negrito os títulos, sem sobrepor trechos")
    func styleRuns() {
        let text = "# T\ntexto `x` e\n```\nc\n```"
        let runs = MarkdownFormatter.styleRuns(in: text)
        let units = Array(text.utf16)
        let pieces = runs.map { (String(decoding: units[$0.range], as: UTF16.self), $0.style) }
        #expect(pieces.map(\.0) == ["# T", "`x`", "```\nc\n```"])
        #expect(pieces.map(\.1) == [.heading, .code, .code])
    }

    // MARK: Contagem

    @Test("A contagem ignora marcadores, cercas, divisórias, linhas de tabela e cartões")
    func counts() {
        #expect(TextCounts(markdown: "uma duas  tres\n\nquatro").words == 4)
        let note = "# Título\n- item um\n- [ ] dois\n> três\n---\n| a | b |\n| --- | --- |\n```\nlet x\n```"
        #expect(TextCounts(markdown: note) == TextCounts(words: 9, characters: 35))
        let card = "![Abbey Road](mural-card:\(UUID().uuidString))"
        #expect(TextCounts(markdown: "ola\n\n\(card)") == TextCounts(words: 1, characters: 3))
        #expect(TextCounts(markdown: "🎉 festa") == TextCounts(words: 1, characters: 7))
        #expect(TextCounts(markdown: "") == .zero)
    }

    // MARK: Trocas sobrepostas

    @Test("Duas trocas no mesmo trecho: vale a primeira e a segunda é descartada, sem passar do fim do texto")
    func overlappingEditsKeepTheFirst() {
        let text = Array("0123456789".utf16)
        func result(_ edits: MarkdownEdits) -> String { String(decoding: edits.apply(to: text), as: UTF16.self) }

        var cross = MarkdownEdits()
        cross.replace(2..<6, with: Array("X".utf16))
        cross.replace(4..<8, with: Array("Y".utf16))
        #expect(result(cross) == "01X6789")

        var inside = MarkdownEdits()
        inside.delete(2..<8)
        inside.insert(Array("Z".utf16), at: 5)
        #expect(result(inside) == "0189")

        // Controle: inserir na borda de um trecho trocado não é sobreposição.
        var edge = MarkdownEdits()
        edge.replace(2..<4, with: Array("AB".utf16))
        edge.insert(Array("Z".utf16), at: 4)
        #expect(result(edge) == "01ABZ456789")
        #expect(edge.items.count == 2)
    }
}

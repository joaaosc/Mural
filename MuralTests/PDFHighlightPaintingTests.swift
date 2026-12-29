import AppKit
import MuralKit
import PDFKit
import Testing

@testable import Mural

/// A ida e a volta dos destaques: seleção → `PDFHighlight` → anotação na página, a diferença por `id` e o trecho que não bate.
@MainActor
@Suite("Destaques do PDF: seleção, anotação e lista do painel")
struct PDFHighlightPaintingTests {
    @Test("As amostras de cor continuam visíveis nos menus do PDF")
    func swatchMenuImagesStayVisible() {
        for color in PDFHighlightGeometry.choices {
            let item = MenuAction.item(color.displayName, image: PDFKitView.Coordinator.swatchImage(color)) {}
            #expect(item.image != nil)
            #expect(item.preferredImageVisibility == .visible)
        }
        #expect(MenuAction.item("Remover Destaque") {}.preferredImageVisibility == .automatic)
    }

    /// A segunda página tem texto bastante para quebrar em várias linhas na largura do PDF de teste.
    private static let pages = [
        "Primeira página com um trecho para marcar.",
        String(repeating: "Segunda página com uma frase longa que ocupa mais de uma linha do documento. ", count: 4),
    ]

    private func range(of term: String, onPage index: Int, in document: PDFDocument) throws -> NSRange {
        let text = try #require(document.page(at: index)?.string) as NSString
        let range = text.range(of: term)
        try #require(range.location != NSNotFound)
        return range
    }

    /// O PDFKit pode devolver a cor convertida de espaço: compara os componentes em sRGB.
    private func sameColor(_ lhs: NSColor, _ rhs: NSColor) -> Bool {
        guard let lhs = lhs.usingColorSpace(.sRGB), let rhs = rhs.usingColorSpace(.sRGB) else { return false }
        return abs(lhs.redComponent - rhs.redComponent) < 0.01 && abs(lhs.greenComponent - rhs.greenComponent) < 0.01
            && abs(lhs.blueComponent - rhs.blueComponent) < 0.01 && abs(lhs.alphaComponent - rhs.alphaComponent) < 0.01
    }

    private func highlight(_ term: String, onPage index: Int, in document: PDFDocument, color: StickyColor = .yellow) throws
        -> PDFHighlight
    {
        let range = try range(of: term, onPage: index, in: document)
        return PDFHighlight(page: index, start: range.location, length: range.length, color: color, text: term)
    }

    @Test("A seleção vira um destaque da página certa, com o intervalo e o trecho do texto dela")
    func selectionBecomesHighlight() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        let range = try range(of: "frase longa", onPage: 1, in: document)
        let selection = try #require(document.page(at: 1)?.selection(for: range))
        let highlights = PDFHighlightGeometry.highlights(from: selection, in: document, color: .green)
        #expect(highlights.count == 1)
        let first = try #require(highlights.first)
        #expect(first.page == 1)
        #expect(first.start == range.location)
        #expect(first.length == range.length)
        #expect(first.text == "frase longa")
        #expect(first.color == .green)
    }

    @Test("Uma seleção que atravessa páginas vira um destaque por página")
    func selectionAcrossPagesBecomesOnePerPage() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        let selection = try #require(
            document.page(at: 0)?.selection(for: try range(of: "trecho para marcar", onPage: 0, in: document)))
        selection.add(try #require(document.page(at: 1)?.selection(for: try range(of: "Segunda", onPage: 1, in: document))))
        let highlights = PDFHighlightGeometry.highlights(from: selection, in: document, color: .yellow)
        #expect(highlights.map(\.page) == [0, 1])
        #expect(highlights.map(\.text) == ["trecho para marcar", "Segunda"])
    }

    @Test("O destaque vira uma anotação só na página dele, com quatro pontos por linha relativos à origem")
    func highlightBecomesAnnotation() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        let text = try #require(document.page(at: 1)?.string)
        let marked = PDFHighlight(
            page: 1, start: 0, length: (text as NSString).length, color: .blue,
            text: String(text.prefix(PDFHighlight.maximumTextLength)))
        let painter = PDFHighlightPainter()
        let entries = try #require(painter.apply([marked], to: document))
        #expect(entries.map(\.isLocated) == [true])
        #expect(entries.first?.pageLabel == "2")
        #expect(document.page(at: 0)?.annotations.isEmpty == true)
        let annotations = try #require(document.page(at: 1)?.annotations)
        #expect(annotations.count == 1)
        let annotation = try #require(annotations.first)
        #expect(sameColor(annotation.color, PDFHighlightGeometry.ink(.blue)))

        let lines = try #require(PDFHighlightGeometry.locate(marked, in: document)).selectionsByLine().count
        #expect(lines >= 2, "o texto da página quebra em mais de uma linha")
        let points = try #require(annotation.quadrilateralPoints).map(\.pointValue)
        #expect(points.count == 4 * lines)
        // Relativos à origem do `bounds`: dentro dele, e a menor coordenada encosta no zero.
        let size = annotation.bounds.size
        #expect(points.allSatisfy { $0.x > -0.01 && $0.y > -0.01 && $0.x < size.width + 0.01 && $0.y < size.height + 0.01 })
        #expect(abs(points.map(\.x).min() ?? 1) < 0.01)
        #expect(abs(points.map(\.y).min() ?? 1) < 0.01)
        // Em Z: alto-esquerda, alto-direita, baixo-esquerda, baixo-direita.
        #expect(points[0].y > points[2].y)
        #expect(points[1].x > points[0].x)
        #expect(points[3].x > points[2].x)
    }

    @Test("Trecho que não bate com o texto (ou fora do documento) fica não localizado e não é pintado")
    func mismatchedHighlightIsNotPainted() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        var changed = try highlight("trecho para marcar", onPage: 0, in: document)
        changed.text = "outro texto qualquer"
        let missingPage = PDFHighlight(page: 9, start: 0, length: 4, text: "Nada")
        let pastTheEnd = PDFHighlight(page: 0, start: 10_000, length: 4, text: "Nada")
        // Um mural já guardado na biblioteca não passa pela conferência da importação: o rótulo não pode encerrar o app.
        let largestPage = PDFHighlight(page: .max, start: 0, length: 4, text: "Nada")
        let painter = PDFHighlightPainter()
        let entries = try #require(painter.apply([changed, missingPage, pastTheEnd, largestPage], to: document))
        #expect(entries.map(\.isLocated) == [false, false, false, false])
        #expect(entries.map(\.pageLabel) == ["1", "10", "1", "\(Int.max)"])
        #expect(document.page(at: 0)?.annotations.isEmpty == true)
        #expect(document.page(at: 1)?.annotations.isEmpty == true)
    }

    @Test("Uma lista nova muda só a diferença: a cor repinta a mesma anotação e apagar tira só aquela")
    func onlyTheDifferenceChanges() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        let first = try highlight("Primeira", onPage: 0, in: document)
        let second = try highlight("trecho", onPage: 0, in: document)
        let painter = PDFHighlightPainter()
        _ = painter.apply([first, second], to: document)
        let page = try #require(document.page(at: 0))
        #expect(page.annotations.count == 2)
        let before = try #require(page.annotations.first { painter.highlightID(for: $0) == first.id })

        var recolored = first
        recolored.color = .pink
        _ = painter.apply([recolored], to: document)
        #expect(page.annotations.count == 1)
        let after = try #require(page.annotations.first)
        #expect(after === before, "trocar a cor não recria a anotação")
        #expect(sameColor(after.color, PDFHighlightGeometry.ink(.pink)))
        #expect(painter.apply([recolored], to: document) == nil, "a mesma lista não muda nada")
    }

    @Test("A seleção que toca um destaque pintado o encontra; a que não toca, não")
    func selectionFindsTouchedHighlights() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        let marked = try highlight("trecho para marcar", onPage: 0, in: document)
        let painter = PDFHighlightPainter()
        _ = painter.apply([marked], to: document)
        let page = try #require(document.page(at: 0))
        let touching = page.selection(for: try range(of: "para", onPage: 0, in: document))
        let apart = page.selection(for: try range(of: "Primeira", onPage: 0, in: document))
        #expect(painter.highlightIDs(touching: touching, in: document) == [marked.id])
        #expect(painter.highlightIDs(touching: apart, in: document).isEmpty)
    }

    @Test("Tirar os trechos já marcados de um intervalo deixa os pedaços de fora, em ordem, e o que só encosta não corta")
    func subtractingCoveredRanges() {
        func pieces(_ covered: [NSRange], from range: NSRange = NSRange(location: 0, length: 10)) -> [NSRange] {
            PDFHighlightGeometry.subtracting(covered, from: range)
        }
        #expect(pieces([]) == [NSRange(location: 0, length: 10)])
        #expect(pieces([NSRange(location: 3, length: 2)]) == [NSRange(location: 0, length: 3), NSRange(location: 5, length: 5)])
        #expect(pieces([NSRange(location: 0, length: 20)]).isEmpty)
        #expect(pieces([NSRange(location: 0, length: 10)]).isEmpty)
        // Fora de ordem e depois do fim.
        #expect(
            pieces([NSRange(location: 8, length: 5), NSRange(location: 2, length: 2)])
                == [NSRange(location: 0, length: 2), NSRange(location: 4, length: 4)])
        // Só encosta nas pontas: nada some.
        #expect(pieces([NSRange(location: 10, length: 5), NSRange(location: 0, length: 0)]) == [NSRange(location: 0, length: 10)])
        // Sobrepostos entre si.
        #expect(
            pieces([NSRange(location: 2, length: 4), NSRange(location: 3, length: 4)])
                == [NSRange(location: 0, length: 2), NSRange(location: 7, length: 3)])
        // Cobre desde antes do começo.
        #expect(pieces([NSRange(location: 0, length: 6)], from: NSRange(location: 4, length: 6)) == [NSRange(location: 6, length: 4)])
    }

    @Test("Uma seleção que engloba um destaque e texto solto ganha destaque só no texto solto")
    func selectionOverAMarkedStretchOnlyMarksTheRest() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        let marked = try highlight("Primeira", onPage: 0, in: document)
        let page = try #require(document.page(at: 0))
        let selection = try #require(page.selection(for: try range(of: "Primeira página com", onPage: 0, in: document)))
        let selected = selection.range(at: 0, on: page)

        let created = PDFHighlightGeometry.highlights(from: selection, in: document, color: .green, excluding: [marked])

        #expect(created.count == 1)
        let rest = try #require(created.first)
        #expect(rest.start == marked.start + marked.length, "começa onde o destaque antigo termina")
        #expect(rest.start + rest.length == NSMaxRange(selected), "vai até o fim da seleção")
        #expect(rest.color == .green)
        // Sem nada marcado, a seleção inteira vira destaque; toda dentro do destaque, não sobra nada.
        #expect(PDFHighlightGeometry.highlights(from: selection, in: document, color: .green).count == 1)
        let inside = try #require(page.selection(for: try range(of: "Prim", onPage: 0, in: document)))
        #expect(PDFHighlightGeometry.highlights(from: inside, in: document, color: .green, excluding: [marked]).isEmpty)
    }

    @Test("Há texto na seleção quando algum caractere não é espaço, sem montar o texto todo")
    func selectionTextDetection() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        let page = try #require(document.page(at: 0))
        let word = try #require(page.selection(for: try range(of: "Primeira", onPage: 0, in: document)))
        let space = page.selection(for: NSRange(location: 8, length: 1))
        #expect(PDFHighlightGeometry.hasText(word))
        #expect(!PDFHighlightGeometry.hasText(space))
        #expect(!PDFHighlightGeometry.hasText(nil))
        // Uma seleção em duas páginas, a primeira só de espaço, acha o texto da segunda.
        let both = PDFSelection(document: document)
        if let space { both.add(space) }
        both.add(try #require(document.page(at: 1)?.selection(for: try range(of: "Segunda", onPage: 1, in: document))))
        #expect(PDFHighlightGeometry.hasText(both))
    }

    @Test("O estado selecionado da linha de destaque vai no rótulo, depois do não localizado")
    func highlightRowLabelCarriesSelection() {
        func entry(isLocated: Bool) -> ReadingHighlightEntry {
            ReadingHighlightEntry(
                highlight: PDFHighlight(page: 3, start: 0, length: 9, color: .yellow, text: "um\n  trecho"), pageLabel: "iv",
                isLocated: isLocated)
        }
        #expect(ReadingHighlightRow.accessibilityText(for: entry(isLocated: true), isSelected: false) == "Página iv, amarelo: um trecho")
        #expect(
            ReadingHighlightRow.accessibilityText(for: entry(isLocated: true), isSelected: true)
                == "Página iv, amarelo, selecionado: um trecho")
        #expect(
            ReadingHighlightRow.accessibilityText(for: entry(isLocated: false), isSelected: true)
                == "Página iv, amarelo, não localizado, selecionado: um trecho")
    }

    @Test("A cor escolhida por último vira a padrão; Destacar sem cor usa ela")
    func lastChosenColorBecomesTheDefault() throws {
        let suite = "MuralPDFHighlightColorTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let tools = ReadingHighlights(defaults: defaults)
        var applied: [StickyColor] = []
        var shown: [UUID] = []
        tools.attach(
            PDFHighlightCommands(apply: { color, _ in applied.append(color) }, remove: { _ in }, show: { shown.append($0) }),
            owner: defaults)
        tools.apply()
        tools.apply(.blue)
        tools.apply()
        #expect(applied == [.yellow, .blue, .blue])
        defaults.set(StickyColor.orange.rawValue, forKey: ReadingHighlights.colorKey)
        #expect(tools.lastColor == .yellow, "só as quatro cores oferecidas valem como padrão")

        // Linha não localizada: marca, mas não leva o PDF a lugar nenhum.
        let lost = ReadingHighlightEntry(
            highlight: PDFHighlight(page: 0, start: 0, length: 1, text: "x"), pageLabel: "1", isLocated: false)
        tools.publish([lost])
        tools.select(lost.id)
        #expect(tools.selectedEntry == lost.id)
        #expect(shown.isEmpty)
        tools.detach(owner: defaults)
        #expect(tools.entries.isEmpty)
        #expect(tools.selectedEntry == nil)
    }
}

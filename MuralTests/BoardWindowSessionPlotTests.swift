import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Função e gráfico completo no mural", .serialized)
@MainActor
struct BoardWindowSessionPlotTests {
    @Test("Arrastar um controle grava uma vez, com uma entrada de desfazer, e fechar a janela não perde o que está na tela")
    func dragging() async throws {
        let fixture = try await BoardWindowSessionTableTests.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var created: UUID?
        await fixture.grouped { created = fixture.session.createCard(.plot) }
        let id = try #require(created)
        var saved: PlotSnapshot? { fixture.model.item(id: id)?.plot }
        #expect(saved == .starter && fixture.session.path == [.item(id)] && fixture.undo.undoActionName == "Nova Função")

        var plot = PlotSnapshot.starter
        await fixture.grouped {
            for value in [2.5, 3, 4] {
                plot.setValue(value, of: "a")
                fixture.session.setPlotDraft(plot, for: id)
                #expect(saved == .starter)
            }
            #expect(fixture.session.hasUnsavedChanges)
            fixture.session.commitPageDrafts()
        }
        #expect(saved?.controls.first?.value == 4 && fixture.undo.undoActionName == "Editar Função")
        fixture.undo.undo()
        #expect(saved == .starter)

        plot.expressions = ["x^2"]
        plot.updateControls()
        fixture.session.setPlotDraft(plot, for: id)
        await fixture.grouped { await fixture.session.prepareToClose() }
        #expect(saved?.expressions == ["x^2"] && saved?.controls.isEmpty == true && !fixture.session.hasUnsavedChanges)
    }

    @Test("Fechar a janela com o cursor numa conta ou numa célula grava o que estava digitado", arguments: [ItemKind.plot, .table])
    func closingWindow(kind: ItemKind) async throws {
        let fixture = try await BoardWindowSessionTableTests.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var created: UUID?
        await fixture.grouped { created = fixture.session.createCard(kind) }
        let id = try #require(created)
        fixture.session.setPlotDraft(kind == .plot ? PlotSnapshot(expressions: ["x^2"]) : nil, for: id)
        fixture.session.setCellDraft(kind == .table ? TableCellDraft(place: .init(row: 0, column: 0), text: "12") : nil, for: id)
        // O caminho da janela de verdade: ele bloqueia novas edições antes de chamar `prepareToClose`.
        await fixture.grouped { await fixture.session.handleWindowWillClose() }
        let item = try #require(fixture.model.item(id: id))
        #expect(item.plot?.expressions == (kind == .plot ? ["x^2"] : nil) && item.table?.rows[0][0] == (kind == .table ? .number(12) : nil))
    }

    @Test(
        "Uma conta com erro diz o motivo; 1.000 avisa que vale 1",
        arguments: [
            ("a*sin(b*x)", nil), ("", nil), ("0,125*x", nil), ("sin(x", "Falta um valor"), ("sin x", "parênteses"), ("foo(x)", "foo"),
            ("1.000*x", "1.000 = 1"), ("max(1)", "max"),
        ] as [(String, String?)])
    func expressionNotes(expression: String, expected: String?) {
        let note = PlotExpressionList.note(expression)
        if let expected { #expect(note?.contains(expected) == true, "\(note ?? "nil")") } else { #expect(note == nil) }
    }

    @Test("Um campo de número aceita vírgula, ponto e conta, e recusa o resto")
    func numberField() {
        #expect(ChartNumberField.number("2,5") == 2.5 && ChartNumberField.number("-1.5") == -1.5)
        #expect(ChartNumberField.number("pi/2") == .pi / 2)
        for text in ["", "abc", "1/0", "2,5,1"] { #expect(ChartNumberField.number(text) == nil, "\(text)") }
    }

    @Test("Todo tipo de gráfico completo sai em imagem e se descreve em palavras", arguments: TableSnapshot.Chart.Kind.allCases)
    func completeCharts(kind: TableSnapshot.Chart.Kind) throws {
        var chart = TableSnapshot.Chart(kind: kind, category: kind == .scatter ? 1 : 0, values: kind == .histogram ? [2] : [2, 3])
        chart.trend = .linear
        chart.errors = [2: 4]
        chart.reference = .init(value: 12, label: "Meta")
        var table = TableSnapshot.measures
        table.chart = chart.cleaned()
        #expect(BoardWindowSession.chartImage(of: table, title: "Medidas") != nil)
        let spoken = TableChart.spokenParts(of: table, chart.cleaned())
        #expect(spoken.first == kind.spokenName && spoken.count > 1)
        if kind == .scatter { #expect(spoken.contains { $0.contains("R² = ") }) }
        let descriptor = TableChartDescriptor(title: "Medidas", table: table, chart: chart.cleaned()).makeChartDescriptor()
        #expect(descriptor.series.allSatisfy { !$0.dataPoints.isEmpty })
    }

    @Test("O valor lido ao lado do ponto traz a margem de erro; em porcentagem empilhada, a parte da linha")
    func valueText() throws {
        let table = TableSnapshot.measures
        var chart = TableSnapshot.Chart(kind: .line, category: 0, values: [2, 3])
        chart.errors = [2: 4]
        let point = try #require(table.chartData(chart).series.first?.points.first)
        #expect(CompleteChart.valueText(point, table: table, chart: chart).contains(" ± "))
        chart = .init(kind: .bar, category: 0, values: [2, 3])
        chart.stacking = .percent
        let share = try #require(table.chartData(chart).series.first?.points.first)
        #expect(CompleteChart.valueText(share, table: table, chart: chart).contains("%"))
    }

    @Test(
        "A figura sai no tamanho pedido: PDF com desenho, e não uma foto dele, e PNG de alta resolução",
        arguments: FigureOptions.Size.allCases)
    func figures(size: FigureOptions.Size) throws {
        var table = TableSnapshot.measures
        table.chart = .init(kind: .bar, category: 0, values: [2, 3])
        for item in [BoardItem(kind: .plot, title: "Onda", plot: .starter), BoardItem(kind: .table, title: "Medidas", table: table)] {
            var options = FigureOptions(size: size)
            let data = try #require(FigureRenderer.pdf(of: item, options: options))
            let page = try #require(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init)?.page(at: 1))
            #expect(page.getBoxRect(.mediaBox).size == size.points)
            // Um PDF com uma imagem dentro ficaria borrado ao aumentar.
            #expect(!hasImage(try #require(page.dictionary)))

            options.isTransparent = true
            let image = try #require(FigureRenderer.image(of: item, options: options))
            #expect(abs(CGFloat(image.width) - size.points.width * size.pixelScale) <= 1)
            let corner = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: 1, y: 1))
            #expect(corner.alphaComponent == 0)
        }
    }

    /// Procura uma imagem na página e nos grupos de desenho dentro dela.
    private func hasImage(_ dictionary: CGPDFDictionaryRef) -> Bool {
        var resources: CGPDFDictionaryRef?
        var objects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources,
            CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects
        else { return false }
        var found = false
        CGPDFDictionaryApplyBlock(
            objects,
            { _, value, _ in
                var stream: CGPDFStreamRef?
                var subtype: UnsafePointer<CChar>?
                guard CGPDFObjectGetValue(value, .stream, &stream), let stream, let inner = CGPDFStreamGetDictionary(stream) else {
                    return true
                }
                CGPDFDictionaryGetName(inner, "Subtype", &subtype)
                found = subtype.map { String(cString: $0) } == "Image" || hasImage(inner)
                return !found
            }, nil)
        return found
    }

    @Test("Copiar a figura põe PDF e imagem na área de transferência")
    func copyingFigure() async throws {
        let fixture = try await BoardWindowSessionTableTests.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var created: UUID?
        await fixture.grouped { created = fixture.session.createCard(.plot) }
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MuralTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let item = try #require(created.flatMap(fixture.model.item))
        await fixture.session.copyFigure(of: item, options: FigureOptions(size: .column), to: pasteboard)
        #expect(pasteboard.data(forType: .pdf) != nil && fixture.session.notice == nil)
        // No tamanho de papel, e não em 1/72 de polegada por ponto: colada, a figura de 8,5 cm teria 70.
        let pasted = try #require(pasteboard.data(forType: .png).flatMap(NSBitmapImageRep.init))
        #expect(abs(pasted.size.width - 241) < 1 && pasted.pixelsWide > 2_000)
        let image = try #require(FigureRenderer.image(of: item, options: FigureOptions(size: .column)))
        let url = try await BoardImageExporter.encodePNG(image, name: "Figura", pixelsPerInch: 600)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(abs(try #require(NSBitmapImageRep(data: Data(contentsOf: url))).size.width - 241) < 1)
    }

    @Test("A figura vai para o papel: com o Mac no escuro ela sai igual")
    func figureIgnoresDarkMode() throws {
        var table = TableSnapshot.measures
        table.chart = .init(kind: .scatter, category: 1, values: [2, 3])
        table.chart?.trend = .linear
        table.chart?.reference = .init(value: 12, label: "Meta")
        let item = BoardItem(kind: .table, title: "Medidas", table: table)
        let before = NSApp.appearance
        defer { NSApp.appearance = before }
        let images = try [NSAppearance.Name.aqua, .darkAqua].map { name in
            NSApp.appearance = NSAppearance(named: name)
            let image = try #require(FigureRenderer.image(of: item, options: FigureOptions(size: .slide)))
            return try #require(NSBitmapImageRep(cgImage: image).tiffRepresentation)
        }
        #expect(images[0] == images[1])
    }
    @Test("Duas mil linhas com nomes no eixo não param a janela")
    func manyNamesDrawFast() throws {
        // Comparado com o mesmo desenho num eixo de datas, para a carga do Mac pesar igual nos dois. Com o eixo do sistema eram 35 vezes.
        let clock = ContinuousClock()
        let times = try [TableSnapshot.Column.Kind.text, .date].map { kind in
            let rows: [[TableSnapshot.Value]] = (0..<2_000).map { row in
                let day = Date(timeIntervalSinceReferenceDate: Double(row) * 86_400)
                return [kind == .date ? .date(day) : .text("Cidade \(row)"), .number(Double(row % 17))]
            }
            let table = TableSnapshot(columns: [.init(name: "X", kind: kind), .init(name: "Y", kind: .number)], rows: rows)
            let chart = TableSnapshot.Chart(kind: .line, category: 0, values: [1])
            return try clock.measure {
                _ = try #require(ImageRenderer(content: TableChart(table: table, chart: chart).frame(width: 420, height: 300)).cgImage)
            }
        }
        #expect(times[0] < times[1] * 10)
    }
}

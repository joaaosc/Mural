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
}

import AppKit
import MuralKit
import NumberKit
import SwiftUI
import Testing

@testable import Mural

/// O MathPackage como produto: o que a compra abre, o que continua livre sem ela e o caminho inteiro, do dado colado à figura.
/// As contas têm suítes próprias (`NumberKitTests`); `scripts/test-mathpackage.sh` roda tudo junto.
@Suite("MathPackage", .serialized)
@MainActor
struct MathPackageTests {
    private typealias Fixture = BoardWindowSessionTableTests.Fixture

    private static let locale = Locale(identifier: "pt_BR")
    private static let markdown = "| Tempo | Altura |\n| --: | --: |\n| 1 | 2 |\n| 2 | 3 |\n| 3 | 5 |\n| 4 | 4 |"

    /// Um mural com o que o pacote cria: uma tabela com tendência e uma função.
    private func board() async throws -> (fixture: Fixture, table: UUID, plot: UUID) {
        let fixture = try await BoardWindowSessionTableTests.makeFixture()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MuralTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString(Self.markdown, forType: .string)
        await fixture.grouped {
            await fixture.session.importPasted(PasteboardImporter.read(from: pasteboard), into: nil, animation: nil)
        }
        let table = try #require(fixture.model.board.items.first { $0.table != nil }?.id)
        var chart = TableSnapshot.Chart(kind: .scatter, category: 0, values: [1])
        chart.trend = .linear
        await fixture.grouped { fixture.session.setChart(chart, isShown: true, for: table) }
        var plot: UUID?
        await fixture.grouped { plot = fixture.session.createCard(.plot) }
        fixture.session.path = []
        return (fixture, table, try #require(plot))
    }

    private func equation(_ item: BoardItem?) throws -> String {
        let table = try #require(item?.table)
        let chart = try #require(table.chart)
        let trend = try #require(table.chartData(chart).series.first?.trend).get()
        let fit = try #require(trend.rSquared).formatted(.number.precision(.fractionLength(4)).locale(Self.locale))
        return "\(trend.equation(locale: Self.locale)) R²=\(fit)"
    }

    @Test("Do dado colado à figura: a reta é a certa, acompanha a célula mudada, sai em PDF e volta igual ao reabrir")
    func journey() async throws {
        let (fixture, tableID, plotID) = try await board()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        // Contas feitas à mão: x̄ = 2,5 e ȳ = 3,5; inclinação 4/5; R² = 1 − 1,8/5.
        #expect(try equation(fixture.model.item(id: tableID)) == "y = 0,8·x + 1,5 R²=0,6400")

        // Com 6 na última linha: inclinação 7/5 e R² = 1 − 0,2/10.
        await fixture.grouped { fixture.session.editTable(tableID) { $0.setText("6", row: 3, column: 1) } }
        #expect(try equation(fixture.model.item(id: tableID)) == "y = 1,4·x + 0,5 R²=0,9800")
        fixture.undo.undo()
        #expect(try equation(fixture.model.item(id: tableID)) == "y = 0,8·x + 1,5 R²=0,6400")
        fixture.undo.redo()

        let table = try #require(fixture.model.item(id: tableID))
        let plot = try #require(fixture.model.item(id: plotID))
        for item in [table, plot] { #expect(FigureRenderer.pdf(of: item, options: FigureOptions()) != nil) }

        await fixture.session.prepareToClose()
        let reopened = try await reopen(fixture)
        #expect(reopened.item(id: tableID)?.table == table.table && reopened.item(id: plotID)?.plot == plot.plot)
    }

    private func reopen(_ fixture: Fixture) async throws -> BoardModel {
        let library = BoardLibrary(rootDirectory: fixture.directory)
        let session = BoardWindowSession(route: .saved(fixture.session.boardID), registry: BoardSessionRegistry(library: library))
        await session.load()
        return try #require(session.model)
    }

    @Test("Criar função, mudar as contas e abrir a figura pedem o pacote", arguments: [true, false])
    func paidActions(isUnlocked: Bool) async throws {
        let (fixture, tableID, plotID) = try await board()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        await NumberKitAccess.$isUnlocked.withValue(isUnlocked) {
            session.setPlotDraft(PlotSnapshot(expressions: ["x^2"]), for: plotID)
            await fixture.grouped { session.commitPageDrafts() }
            #expect((fixture.model.item(id: plotID)?.plot?.expressions == ["x^2"]) == isUnlocked)

            session.requestFigureExport(tableID)
            #expect((session.figureExport != nil) == isUnlocked)
            session.figureExport = nil

            let count = fixture.model.board.items.count
            var created: UUID?
            await fixture.grouped { created = session.createCard(.plot) }
            #expect((created != nil) == isUnlocked && fixture.model.board.items.count == count + (isUnlocked ? 1 : 0))
        }
    }

    @Test("Em Release o pacote só abre à venda E comprado; “ainda não sei” não abre, e a venda segue desligada")
    func releaseRule() {
        #expect(NumberKitAccess.allows(isForSale: true, ownership: .owned))
        #expect(!NumberKitAccess.allows(isForSale: true, ownership: .unknown))
        #expect(!NumberKitAccess.allows(isForSale: true, ownership: .notOwned))
        #expect(!NumberKitAccess.allows(isForSale: false, ownership: .owned))
        // Muda junto com a autorização do titular para vender.
        #expect(!StoreProduct.mathPackage.isForSale)
    }

    @Test("Campos numéricos e lista de funções recusam divisões impossíveis encobertas e literais minúsculos (A2)")
    func invalidExpressionsRejectedInUI() {
        for invalid in ["1/(1/0)", "min(1/0;2)", "atan(1/0)", "1/ln(0)", "(sqrt(-1))^0", "1^sqrt(-1)", "1e-400"] {
            #expect(ChartNumberField.number(invalid) == nil, "\(invalid) deveria ser recusado")
        }
        #expect(PlotExpressionList.note("1e-400") != nil)
        #expect(ChartNumberField.number("0e-400") == 0)
    }

    @Test("“Nova Função” no Abrir Rápido só com o pacote; “Nova Tabela” sempre", arguments: [true, false])
    func quickOpen(isUnlocked: Bool) async throws {
        let (fixture, _, _) = try await board()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        await fixture.session.prepareToClose()
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: BoardLibrary(rootDirectory: fixture.directory)))
        let session = try #require(tabs.open(.saved(fixture.session.boardID), title: "Tabelas")).session
        await session.load()
        try BoardWindowSessionTableTests.makeReady(session)
        session.path = []
        let titles = NumberKitAccess.$isUnlocked.withValue(isUnlocked) { Set(QuickOpenCommands.items(for: tabs).map(\.title)) }
        #expect(titles.contains("Nova Função") == isUnlocked && titles.contains("Nova Tabela"))
        await tabs.closeAll()
    }

    @Test("Sem o pacote nada some: ver, copiar, editar a célula, trocar o título, desfazer, salvar e reabrir seguem funcionando")
    func lockedBoardKeepsEverything() async throws {
        let (fixture, tableID, plotID) = try await board()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let plot = try #require(fixture.model.item(id: plotID)?.plot)
        try await NumberKitAccess.$isUnlocked.withValue(false) {
            await fixture.grouped { session.editTable(tableID) { $0.setText("6", row: 3, column: 1) } }
            #expect(try equation(fixture.model.item(id: tableID)) == "y = 1,4·x + 0,5 R²=0,9800")

            var chart = try #require(fixture.model.item(id: tableID)?.table?.chart)
            chart.title = "Queda"
            await fixture.grouped { session.setChart(chart, isShown: true, for: tableID) }
            await fixture.grouped { session.showTable(asChart: false, for: tableID) }
            #expect(fixture.model.item(id: tableID)?.table?.chart == chart)
            fixture.undo.undo()
            #expect(fixture.model.item(id: tableID)?.table?.showsChart == true)

            let pasteboard = NSPasteboard(name: NSPasteboard.Name("MuralTests-\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            let function = try #require(fixture.model.item(id: plotID))
            await session.copyFigure(of: function, options: FigureOptions(size: .column), to: pasteboard)
            #expect(pasteboard.data(forType: .png) != nil)

            await session.prepareToClose()
            let reopened = try await reopen(fixture)
            #expect(reopened.item(id: tableID)?.table?.chart == chart && reopened.item(id: plotID)?.plot == plot)
        }
    }

    /// As telas nascem e rodam dentro de `withValue`: nada aqui espera a volta do laço de eventos.
    @Test("Cada tela mostra o que é pago só com o pacote, e o que é livre sempre", arguments: [true, false])
    func screens(isUnlocked: Bool) async throws {
        let (fixture, tableID, plotID) = try await board()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let table = try #require(fixture.model.item(id: tableID))
        let item = try #require(fixture.model.item(id: plotID))
        let snapshot = try #require(table.table)
        let chart = try #require(snapshot.chart)
        let plot = try #require(item.plot)

        func check(_ view: () -> some View, paid: [String], free: [String]) {
            NumberKitAccess.$isUnlocked.withValue(isUnlocked) {
                let form = OffscreenForm(view())
                defer { form.close() }
                for id in free { #expect(form.shows(id), "\(id) deveria aparecer sempre") }
                for id in paid { #expect(form.shows(id) == isUnlocked, "\(id)") }
            }
        }
        check(
            { TableDetailView(item: table, table: snapshot, session: fixture.session) },
            paid: ["table-totals-button", "table-export-figure"], free: ["table-edit-chart"])
        check(
            { PlotDetailView(item: item, plot: plot, session: fixture.session) },
            paid: ["plot-export-figure", "plot-expression-0", "plot-add"], free: ["plot-chart", "plot-control-a"])
        check(
            { ChartEditorSheet(cardTitle: "Queda", table: snapshot, chart: chart, onCancel: {}, onSave: { _ in }) },
            paid: ["chart-trend", "chart-category"], free: ["chart-title", "chart-unit", "chart-preview"])
        check({ ExtensionsSettingsView(purchases: AppPurchases()) }, paid: ["extensions-mathpackage"], free: [])
        NumberKitAccess.$isUnlocked.withValue(isUnlocked) {
            let expectedExtensions = isUnlocked || StoreProduct.mathPackage.isForSale
            #expect(SettingsTab.showsExtensions == expectedExtensions)
            #expect(SettingsTab.resolved(.extensions, showsExtensions: expectedExtensions) == (expectedExtensions ? .extensions : .general))
            #expect(SettingsTab.resolved(.panel, showsExtensions: false) == .panel)
        }
    }

    @MainActor @Observable
    final class Purchase {
        var isOwned = true
    }

    private struct ChartEditorHost: View {
        let purchase: Purchase
        let table: TableSnapshot
        let chart: TableSnapshot.Chart

        var body: some View {
            Text(verbatim: "\(purchase.isOwned)").accessibilityIdentifier("owned-\(purchase.isOwned)")
            ChartEditorSheet(
                cardTitle: "Queda", table: table, chart: chart, isUnlocked: purchase.isOwned, onCancel: {}, onSave: { _ in })
        }
    }

    @Test("Reembolso com o editor de gráfico aberto: as opções continuam ali, para salvar o que já foi feito")
    func refundWhileEditingChart() async throws {
        let (fixture, tableID, _) = try await board()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let table = try #require(fixture.model.item(id: tableID)?.table)
        let purchase = Purchase()
        let form = OffscreenForm(ChartEditorHost(purchase: purchase, table: table, chart: try #require(table.chart)))
        defer { form.close() }
        #expect(form.shows("chart-trend"))
        purchase.isOwned = false
        await waitUntil("a tela receber o reembolso") { form.shows("owned-false") }
        #expect(form.shows("chart-trend"))
    }

    @Test("Reembolso com a função em edição: sair da página grava o rascunho que já existia")
    func refundWhileEditingPlot() async throws {
        let (fixture, _, plotID) = try await board()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let item = try #require(fixture.model.item(id: plotID))
        let session = fixture.session
        await fixture.grouped {
            session.setPlotDraft(PlotSnapshot(expressions: ["x^2"]), for: plotID)
            NumberKitAccess.$isUnlocked.withValue(false) {
                let form = OffscreenForm(PlotDetailView(item: item, plot: item.plot ?? .starter, session: session))
                _ = form.shows("plot-chart")
                form.close()
            }
        }
        await waitUntil("o rascunho ser gravado") { fixture.model.item(id: plotID)?.plot?.expressions == ["x^2"] }
    }

    @Test("Os textos da aba Extensões existem nos cinco idiomas", arguments: ["pt-BR", "en", "es", "de", "fr"])
    func localized(language: String) throws {
        let url = try #require(
            Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language))
        let table = try #require(NSDictionary(contentsOf: url) as? [String: String])
        for text in [
            "Extensões", "Extensões e compras do Buvard", "As compras no app estão desativadas neste Mac.", "Liberado",
            "Dado, gráfico e função vivos no mesmo mural.", "Gráfico completo",
            "Dispersão, área, histograma, várias séries, margem de erro e escala logarítmica.", "Tendência",
            "Reta, polinômio, exponencial, potência e logaritmo, com a equação e o R².", "Função com controles",
            "Digite a sin(b x) e arraste a e b para ver a curva mudar.", "Totais", "Soma, média, mediana e desvio padrão de cada coluna.",
            "Figura para entregar", "PDF nítido em qualquer tamanho e PNG de alta resolução.",
            "Ver, copiar e ler os valores do que já está no mural é sempre gratuito.",
        ] {
            #expect(table[text] != nil, "falta “\(text)” em \(language)")
        }
    }
}

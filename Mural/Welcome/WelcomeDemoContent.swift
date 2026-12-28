import Foundation
import MuralKit
import SwiftUI

/// O mural de exemplo de uma demonstração: um `BoardModel` de verdade, só na memória.
///
/// Nada aqui toca o disco nem a biblioteca de murais da pessoa: o modelo nasce com a gravação adiada (`.deferred`, que nunca
/// grava), a pasta do `BoardStore` não chega a ser criada e nenhum cartão de exemplo tem arquivo. Cada página abre o seu mural
/// do zero, então o que a pessoa mexeu numa página não vai para a seguinte.
struct WelcomeDemoContent {
    let model: BoardModel
    /// Pasta configurada no `BoardStore` (nunca criada em disco, exposta para testes verificarem ausência de gravação).
    let storeDirectory: URL
    /// O cartão que "chega" quando a página abre; `nil` onde nada chega.
    var arrivalID: UUID?
    /// A pasta da demonstração, quando há uma.
    var folderID: UUID?
    /// Quantos traços já vieram prontos, para distinguir rabiscos novos feitos pela pessoa.
    var initialStrokeCount = 0
    /// O que o mural mostra, para a leitura de tela.
    var summary: String
}

/// O conteúdo em memória da demonstração de dados vivos: uma tabela que alterna entre grade e gráficos Swift Charts,
/// ligada por seta a uma lista de acompanhamento no mesmo mural.
struct WelcomeDataContent {
    let model: BoardModel
    /// Pasta configurada no `BoardStore` (nunca criada em disco, exposta para testes verificarem ausência de gravação).
    let storeDirectory: URL
    let tableID: UUID
    let checklistID: UUID
    let chartTitle: String
    let summary: String
}

/// Construtores dos murais de demonstração das boas-vindas.
enum WelcomeDemoContentFactory {
    /// Escolhe um tom de caneta com contraste garantido contra ambos os extremos do gradiente de fundo
    /// (`canvas` e `canvasDeep`) da paleta e aparência atuais (inclusive em Marinho claro + Aumentar Contraste).
    static func adaptivePenColor(
        for palette: ThemePalette = ThemeStore.shared.palette,
        colorScheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> InkColor {
        let appearance = PaletteAppearance(colorScheme: colorScheme, contrast: contrast)
        let tones = palette.tones(appearance)
        let targetRatio = contrast == .increased ? 4.5 : 3.5
        let base = appearance.isDark ? PaletteRGB(0.98, 0.44, 0.44) : PaletteRGB(0.80, 0.14, 0.17)
        let extreme: PaletteRGB = appearance.isDark ? .white : .black

        func minRatio(_ candidate: PaletteRGB) -> Double {
            min(
                PaletteRGB.contrastRatio(candidate, tones.canvas),
                PaletteRGB.contrastRatio(candidate, tones.canvasDeep))
        }

        var chosen = base
        if minRatio(chosen) < targetRatio {
            var low = 0.0
            var high = 1.0
            for _ in 0..<24 {
                let mid = (low + high) / 2
                let mixed = base.mixed(with: extreme, fraction: mid)
                if minRatio(mixed) >= targetRatio {
                    high = mid
                } else {
                    low = mid
                }
            }
            chosen = base.mixed(with: extreme, fraction: high)
        }
        return InkColor(
            red: UInt8(min(max((chosen.red * 255).rounded(), 0), 255)),
            green: UInt8(min(max((chosen.green * 255).rounded(), 0), 255)),
            blue: UInt8(min(max((chosen.blue * 255).rounded(), 0), 255)))
    }

    // MARK: Página 1 — Mural estruturado (pasta com prévia, nota, post-it, seta e tinta)

    static func workspaceContent(penColor: InkColor = adaptivePenColor(colorScheme: .light, contrast: .standard)) -> WelcomeDemoContent {
        let folder = BoardItem(
            kind: .folder,
            title: String(localized: "Fim de semana", comment: "Título da pasta de exemplo na tela de boas-vindas"),
            position: BoardPoint(x: 34, y: 68))
        let insideNote = BoardItem(
            kind: .text,
            title: String(localized: "Roteiro", comment: "Título da nota dentro da pasta de exemplo na tela de boas-vindas"),
            parentID: folder.id,
            text: String(
                localized: "Sábado: feira de manhã e almoço no parque. Domingo: museu depois do café.",
                comment: "Texto da nota dentro da pasta de exemplo na tela de boas-vindas"))
        let insideSticky = BoardItem(
            kind: .sticky,
            title: String(
                localized: "Reservar a mesa para as oito.",
                comment: "Texto da nota adesiva de exemplo na página de organização das boas-vindas"),
            parentID: folder.id,
            text: String(
                localized: "Reservar a mesa para as oito.",
                comment: "Texto da nota adesiva de exemplo na página de organização das boas-vindas"),
            stickyColor: .pink)

        let note = BoardItem(
            kind: .text,
            title: String(localized: "Ideias para a sala", comment: "Título da nota de exemplo na tela de boas-vindas"),
            position: BoardPoint(x: 218, y: 50),
            text: String(
                localized: "Luz quente, madeira à vista e um canto de leitura junto da janela. Nada de branco frio.",
                comment: "Texto da nota de exemplo na tela de boas-vindas"),
            tags: [
                String(localized: "Casa", comment: "Etiqueta de exemplo na tela de boas-vindas"),
                String(localized: "Luz", comment: "Etiqueta de exemplo na tela de boas-vindas"),
            ])

        let stickyText = String(
            localized: "Ligar para o marceneiro amanhã.", comment: "Texto da nota adesiva de exemplo na tela de boas-vindas")
        let arriving = BoardItem(
            kind: .sticky, title: stickyText, position: BoardPoint(x: 548, y: 84), text: stickyText, stickyColor: .yellow)

        let (model, storeDirectory) = makeModel(Board(items: [folder, insideNote, insideSticky, note, arriving]))
        model.addConnector(from: note.id, to: arriving.id)

        // Sublinhado à mão livre sob o post-it, mostrando a tinta integrada ao mesmo mural.
        let underline = (0...22).map { step -> BoardPoint in
            let x = 546 + Double(step) * 5.4
            return BoardPoint(x: x, y: 222 + 3.5 * sin(Double(step) * 1.1))
        }
        model.addStroke(
            InkStroke(points: underline, width: 3, color: penColor, tool: .pen))

        return WelcomeDemoContent(
            model: model,
            storeDirectory: storeDirectory,
            arrivalID: arriving.id,
            folderID: folder.id,
            initialStrokeCount: model.board.ink.count,
            summary: String(
                localized:
                    "Mural de exemplo com uma pasta que guarda cartões, uma nota ligada por seta a uma nota adesiva e desenho à mão livre.",
                comment: "Descrição de acessibilidade da demonstração de organização nas boas-vindas."
            ))
    }

    // MARK: Página 2 — Dados vivos (tabela que vira gráfico nativo)

    static func dataContent() -> WelcomeDataContent {
        let monthColumn = String(localized: "Mês", comment: "Cabeçalho da coluna de meses na tabela de exemplo das boas-vindas")
        let pagesColumn = String(
            localized: "Páginas", comment: "Cabeçalho da coluna de páginas lidas na tabela de exemplo das boas-vindas")
        let tableTitle = String(
            localized: "Leituras do semestre", comment: "Título do cartão de tabela na demonstração das boas-vindas")
        let chartTitle = String(
            localized: "Páginas por mês", comment: "Título do gráfico na demonstração de tabelas das boas-vindas")

        let months = [
            String(localized: "Jan", comment: "Abreviação de janeiro na tabela de exemplo das boas-vindas"),
            String(localized: "Fev", comment: "Abreviação de fevereiro na tabela de exemplo das boas-vindas"),
            String(localized: "Mar", comment: "Abreviação de março na tabela de exemplo das boas-vindas"),
            String(localized: "Abr", comment: "Abreviação de abril na tabela de exemplo das boas-vindas"),
            String(localized: "Mai", comment: "Abreviação de maio na tabela de exemplo das boas-vindas"),
        ]
        let counts: [Double] = [180, 245, 310, 270, 390]

        let initialChart = TableSnapshot.Chart(kind: .bar, category: 0, values: [1], title: chartTitle)
        let snapshot = TableSnapshot(
            columns: [
                TableSnapshot.Column(name: monthColumn, kind: .text),
                TableSnapshot.Column(name: pagesColumn, kind: .number, format: TableSnapshot.NumberFormat(decimals: 0)),
            ],
            rows: zip(months, counts).map { [.text($0), .number($1)] },
            chart: initialChart,
            showsChart: true)

        let tableItem = BoardItem(
            kind: .table,
            title: tableTitle,
            position: BoardPoint(x: 48, y: 56),
            table: snapshot,
            size: BoardSize(width: 360, height: 228))

        let checklistDoc = ChecklistDocument(
            title: String(localized: "Próximos passos", comment: "Título da lista na demonstração de dados das boas-vindas"),
            sections: [
                ChecklistSection(
                    title: "",
                    entries: [
                        ChecklistEntry(
                            text: String(
                                localized: "Colar dados do Excel ou Numbers",
                                comment: "Item de lista na demonstração de dados das boas-vindas"),
                            isDone: true),
                        ChecklistEntry(
                            text: String(
                                localized: "Trocar para barras, linha ou pizza",
                                comment: "Item de lista na demonstração de dados das boas-vindas"),
                            isDone: true),
                        ChecklistEntry(
                            text: String(
                                localized: "Exportar o gráfico em PNG",
                                comment: "Item de lista na demonstração de dados das boas-vindas")),
                        ChecklistEntry(
                            text: String(
                                localized: "Salvar a tabela como CSV",
                                comment: "Item de lista na demonstração de dados das boas-vindas")),
                    ])
            ])
        let checklistItem = BoardItem(
            kind: .checklist,
            title: checklistDoc.title,
            position: BoardPoint(x: 472, y: 50),
            checklist: checklistDoc,
            colorTag: .blue)

        let (model, storeDirectory) = makeModel(Board(items: [tableItem, checklistItem]))
        model.addConnector(from: tableItem.id, to: checklistItem.id)

        return WelcomeDataContent(
            model: model,
            storeDirectory: storeDirectory,
            tableID: tableItem.id,
            checklistID: checklistItem.id,
            chartTitle: chartTitle,
            summary: String(
                localized:
                    "Mural de exemplo com uma tabela que alterna entre grade e gráficos de barras, linha ou pizza, ligada a uma lista.",
                comment: "Descrição de acessibilidade da demonstração de dados vivos nas boas-vindas."
            ))
    }

    // MARK: Modelo isolado

    private static func makeModel(_ board: Board) -> (BoardModel, URL) {
        // Uma pasta que nunca é criada: com a gravação adiada o modelo não escreve nada, e nenhum cartão tem arquivo.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralBoasVindas-\(UUID().uuidString)", isDirectory: true)
        return (BoardModel(board: board, store: BoardStore(directory: directory), persistence: .deferred), directory)
    }
}

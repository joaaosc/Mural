import Foundation
import MuralKit

/// O mural de exemplo de uma demonstração: um `BoardModel` de verdade, só na memória.
///
/// Nada aqui toca o disco nem a biblioteca de murais da pessoa: o modelo nasce com a gravação adiada (`.deferred`, que nunca
/// grava), a pasta do `BoardStore` não chega a ser criada e nenhum cartão de exemplo tem arquivo. Cada página abre o seu mural
/// do zero, então o que a pessoa mexeu numa página não vai para a seguinte.
struct WelcomeDemoContent {
    let model: BoardModel
    /// O cartão que "chega" quando a página abre; `nil` onde nada chega.
    var arrivalID: UUID?
    /// A pasta da demonstração, quando há uma.
    var folderID: UUID?
    /// Os dois cartões da ligação que o botão "Refazer a ligação" desenha de novo.
    var connection: (from: UUID, to: UUID)?
    /// O que o mural mostra, para a leitura de tela.
    var summary: String
}

/// As três demonstrações que são murais (a leitura e a privacidade têm view própria).
enum WelcomeDemoScenario {
    case gather, organize, connect

    func makeContent() -> WelcomeDemoContent {
        switch self {
        case .gather: Self.gatherContent()
        case .organize: Self.organizeContent()
        case .connect: Self.connectContent()
        }
    }

    // MARK: Cartões de exemplo

    private static func note(at x: Double, _ y: Double, parent: UUID? = nil) -> BoardItem {
        BoardItem(
            kind: .text,
            title: String(localized: "Ideias para a sala", comment: "Título da nota de exemplo na tela de boas-vindas"),
            parentID: parent, position: BoardPoint(x: x, y: y),
            text: String(
                localized: "Luz quente, madeira à vista e um canto de leitura junto da janela. Nada de branco frio.",
                comment: "Texto da nota de exemplo na tela de boas-vindas"))
    }

    private static func sticky(at x: Double, _ y: Double, text: String, color: StickyColor) -> BoardItem {
        BoardItem(kind: .sticky, title: text, position: BoardPoint(x: x, y: y), text: text, stickyColor: color)
    }

    private static func link(at x: Double, _ y: Double) -> BoardItem {
        BoardItem(
            kind: .link,
            title: String(localized: "Guia de interface da Apple", comment: "Título do cartão de link de exemplo na tela de boas-vindas"),
            position: BoardPoint(x: x, y: y),
            link: LinkInfo(
                url: URL(string: "https://developer.apple.com/design/human-interface-guidelines")!, siteName: "Apple Developer",
                summary: String(
                    localized: "Princípios e padrões para criar apps que parecem do Mac.",
                    comment: "Resumo do cartão de link de exemplo na tela de boas-vindas"),
                preview: .ready(fetchedAt: .now)))
    }

    private static func makeModel(_ board: Board) -> BoardModel {
        // Uma pasta que nunca é criada: com a gravação adiada o modelo não escreve nada, e nenhum cartão tem arquivo.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralBoasVindas-\(UUID().uuidString)", isDirectory: true)
        return BoardModel(board: board, store: BoardStore(directory: directory), persistence: .deferred)
    }

    // MARK: Páginas

    private static func gatherContent() -> WelcomeDemoContent {
        // Cartões de 240 pt: na área de 696 pt da demonstração cabem dois e uma nota adesiva, sem um cobrir o outro.
        let arriving = sticky(
            at: 548, 28,
            text: String(localized: "Ligar para o marceneiro amanhã.", comment: "Texto da nota adesiva de exemplo na tela de boas-vindas"),
            color: .yellow)
        let board = Board(items: [note(at: 16, 28), link(at: 272, 28), arriving])
        return WelcomeDemoContent(
            model: makeModel(board), arrivalID: arriving.id,
            summary: String(
                localized: "Mural de exemplo com uma nota, um link e uma nota adesiva, que podem ser arrastados.",
                comment: "Descrição de acessibilidade da demonstração de boas-vindas."
            ))
    }

    private static func organizeContent() -> WelcomeDemoContent {
        let folder = BoardItem(
            kind: .folder,
            title: String(localized: "Fim de semana", comment: "Título da pasta de exemplo na tela de boas-vindas"),
            position: BoardPoint(x: 24, y: 28))
        let inside = BoardItem(
            kind: .text,
            title: String(localized: "Roteiro", comment: "Título da nota dentro da pasta de exemplo na tela de boas-vindas"),
            parentID: folder.id,
            text: String(
                localized: "Sábado: feira de manhã e almoço no parque. Domingo: museu depois do café.",
                comment: "Texto da nota dentro da pasta de exemplo na tela de boas-vindas"))
        let board = Board(items: [
            folder, inside, note(at: 292, 28),
            sticky(
                at: 548, 28,
                text: String(
                    localized: "Reservar a mesa para as oito.",
                    comment: "Texto da nota adesiva de exemplo na página de organização das boas-vindas"),
                color: .pink),
        ])
        return WelcomeDemoContent(
            model: makeModel(board), folderID: folder.id,
            summary: String(
                localized:
                    "Mural de exemplo com uma pasta que já guarda uma nota, e uma nota e uma nota adesiva soltas para arrastar até ela.",
                comment: "Descrição de acessibilidade da demonstração de organização das boas-vindas."
            ))
    }

    private static func connectContent() -> WelcomeDemoContent {
        let origin = note(at: 60, 28)
        let target = sticky(
            at: 460, 60,
            text: String(
                localized: "Decidir até sexta.",
                comment: "Texto da nota adesiva de exemplo na página de ligações das boas-vindas"),
            color: .orange)
        let model = makeModel(Board(items: [origin, target]))
        // Um sublinhado à mão livre sob o post-it.
        let underline = (0...22).map { step -> BoardPoint in
            let x = 458 + Double(step) * 5.2
            return BoardPoint(x: x, y: 200 + 4 * sin(Double(step) * 1.1))
        }
        model.addStroke(
            InkStroke(points: underline, width: 3, color: InkColor(red: 214, green: 48, blue: 49), tool: .pen))
        model.addConnector(from: origin.id, to: target.id)
        return WelcomeDemoContent(
            model: model, connection: (origin.id, target.id),
            summary: String(
                localized: "Mural de exemplo com uma nota ligada por uma seta a uma nota adesiva, que tem um sublinhado desenhado à mão.",
                comment: "Descrição de acessibilidade da demonstração de ligações das boas-vindas."
            ))
    }
}

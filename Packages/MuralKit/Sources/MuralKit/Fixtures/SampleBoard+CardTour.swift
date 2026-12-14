#if DEBUG || MURAL_TEST_SUPPORT
import Foundation

extension SampleBoard {
    /// O mural de exemplo mais um cartão de cada tipo que não precisa de arquivo, em vagas livres abaixo dele (nenhum cobre outro).
    /// Serve à prova visual dos tamanhos e das letras: `-uiTestingCardTour` grava este mural no lugar do rascunho de exemplo.
    public static func cardTour(now: Date = .now) -> Board {
        var board = make(now: now)
        func app(_ address: String, x: Double, y: Double) -> BoardItem {
            let draft = AppLinkClassifier.classify(URL(string: address)!)!
            return BoardItem(
                kind: .appLink, title: draft.snapshot.title, createdAt: now, position: BoardPoint(x: x, y: y), appLink: draft.snapshot)
        }
        let rowA = 700.0
        let rowB = 980.0
        board.items += [
            BoardItem(
                kind: .link, title: "Guia de interface da Apple", createdAt: now, position: BoardPoint(x: 80, y: rowA),
                link: LinkInfo(
                    url: URL(string: "https://developer.apple.com/design/human-interface-guidelines")!,
                    summary: "Princípios e padrões para criar apps que parecem do Mac.")),
            BoardItem(
                kind: .music, title: "Kind of Blue", createdAt: now, position: BoardPoint(x: 344, y: rowA),
                music: MusicSnapshot(kind: .album, title: "Kind of Blue", subtitle: "Miles Davis", trackCount: 5)),
            BoardItem(
                kind: .reminder, title: "Comprar pão e leite", createdAt: now, position: BoardPoint(x: 488, y: rowA),
                reminder: ReminderSnapshot(
                    identifier: "tour-1", title: "Comprar pão e leite", dueDate: now.addingTimeInterval(3_600), dueHasTime: true,
                    priority: 1, listTitle: "Casa", listColorHex: "#FF9500")),
            BoardItem(
                kind: .contact, title: "Marina Lopes", createdAt: now, position: BoardPoint(x: 752, y: rowA),
                contact: ContactSnapshot(givenName: "Marina", familyName: "Lopes", organization: "Ateliê Lopes")),
            BoardItem(
                kind: .fileReference, title: "Planta da sala.pdf", createdAt: now, position: BoardPoint(x: 1016, y: rowA),
                fileReference: FileReferenceInfo(
                    displayName: "Planta da sala.pdf", byteCount: 2_400_000, typeIdentifier: "com.adobe.pdf",
                    path: "/Users/exemplo/Documents/Projetos/Planta da sala.pdf")),
            app("https://maps.apple.com/place?coordinate=-22.9519,-43.2105&name=Cristo%20Redentor", x: 80, y: rowB),
            app("https://weather.apple.com/?lat=-23.55&lng=-46.63&city=S%C3%A3o%20Paulo", x: 344, y: rowB),
            app("https://www.icloud.com/notes/0abcDEF", x: 608, y: rowB),
            BoardItem(kind: .audio, title: "Gravação da visita", createdAt: now, position: BoardPoint(x: 872, y: rowB)),
        ]
        board.freeTexts.append(BoardFreeText(text: "Texto livre solto no mural", position: BoardPoint(x: 608, y: rowB + 140)))
        // Os cartões entraram direto em `items`: a versão gravada ainda é a do mural de exemplo, menor que a que eles exigem.
        board.formatVersion = board.requiredFormatVersion
        return board
    }
}
#endif

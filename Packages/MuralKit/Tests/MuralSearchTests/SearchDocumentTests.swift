import Foundation
import MuralKit
import Testing

@testable import MuralSearch

struct SearchDocumentTests {
    private let boardID = BoardID()
    private let date = Date(timeIntervalSince1970: 1_000)

    private func documents(_ board: Board) -> [SearchDocument] {
        SearchDocument.documents(for: board, boardID: boardID, boardName: "Casa", updatedAt: date)
    }

    private func document(titled title: String, in board: Board) throws -> SearchDocument {
        try #require(documents(board).first { $0.title == title })
    }

    @Test func caminhoDePastaESubpasta() throws {
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let sub = BoardItem(kind: .folder, title: "Subpasta", parentID: folder.id)
        let card = BoardItem(kind: .text, title: "Dentro", parentID: sub.id)
        let root = BoardItem(kind: .text, title: "Solto")
        let board = Board(items: [folder, sub, card, root])
        #expect(try document(titled: "Dentro", in: board).path == ["Pasta", "Subpasta"])
        #expect(try document(titled: "Subpasta", in: board).path == ["Pasta"])
        #expect(try document(titled: "Pasta", in: board).path == [])
        #expect(try document(titled: "Solto", in: board).path == [])
    }

    @Test func paiInexistenteDeixaCaminhoVazio() throws {
        let orphan = BoardItem(kind: .text, title: "Órfão", parentID: UUID())
        #expect(try document(titled: "Órfão", in: Board(items: [orphan])).path == [])
    }

    @Test func cicloDePastasNaoTrava() throws {
        var a = BoardItem(kind: .folder, title: "A")
        var b = BoardItem(kind: .folder, title: "B")
        a.parentID = b.id
        b.parentID = a.id
        let path = try document(titled: "A", in: Board(items: [a, b])).path
        #expect(path.count <= 8)
    }

    @Test func documentoDoMural() throws {
        let doc = try #require(documents(Board()).first)
        #expect(doc.id == .board(boardID))
        #expect(doc.kind == .board)
        #expect(doc.title == "Casa")
        #expect(doc.fields == [.title: "Casa"])
        #expect(doc.path == [])
    }

    @Test func textoLivreUsaPrimeiraLinhaComoTitulo() throws {
        let long = String(repeating: "a", count: 100)
        let board = Board(freeTexts: [BoardFreeText(text: "Primeira\nSegunda"), BoardFreeText(text: long)])
        let docs = documents(board)
        let first = try #require(docs.first { $0.title == "Primeira" })
        #expect(first.kind == .freeText)
        #expect(first.fields == [.text: "Primeira\nSegunda"])
        #expect(docs.contains { $0.title.count == 60 })
    }

    @Test func notaEPostitTemCorpo() throws {
        let board = Board(items: [
            BoardItem(kind: .text, title: "Nota", text: "corpo da nota"),
            BoardItem(kind: .sticky, title: "Post", text: "corpo do post-it"),
        ])
        #expect(try document(titled: "Nota", in: board).fields[.text] == "corpo da nota")
        #expect(try document(titled: "Post", in: board).fields[.text] == "corpo do post-it")
    }

    @Test func listaJuntaTituloIntroSecoesEEntradas() throws {
        let list = ChecklistDocument(
            title: "Mercado", intro: "Sábado",
            sections: [ChecklistSection(title: "Frutas", entries: [ChecklistEntry(text: "maçã"), ChecklistEntry(text: "uva")])])
        let item = BoardItem(kind: .checklist, title: "Compras", checklist: list)
        #expect(try document(titled: "Compras", in: Board(items: [item])).fields[.checklist] == "Mercado\nSábado\nFrutas\nmaçã\nuva")
    }

    @Test func linkLembreteMusicaContatoEEmbutido() throws {
        let link = LinkInfo(url: URL(string: "https://exemplo.com/a")!, pageTitle: "Página", siteName: "Exemplo", summary: "Resumo")
        let reminder = ReminderSnapshot(identifier: "x", title: "Pagar", notes: "até sexta", listTitle: "Casa")
        let music = MusicSnapshot(kind: .song, title: "Canção", subtitle: "Artista", albumTitle: "Disco")
        let contact = ContactSnapshot(
            givenName: "Ana", familyName: "Silva", organization: "Acme", phones: [LabeledValue(value: "123")],
            emails: [LabeledValue(label: "work", value: "a@b.c")])
        let attachment = NoteAttachment(fileName: "f", pixelWidth: 1, pixelHeight: 1, card: .music(music))
        let note = BoardItem(kind: .text, title: "Com anexo", attachments: [attachment])
        let board = Board(items: [
            BoardItem(kind: .link, title: "L", link: link),
            BoardItem(kind: .reminder, title: "R", reminder: reminder),
            BoardItem(kind: .music, title: "M", music: music),
            BoardItem(kind: .contact, title: "C", contact: contact),
            BoardItem(
                kind: .fileReference, title: "F",
                fileReference: FileReferenceInfo(displayName: "Relatório.zip", path: "/Users/ana/Projeto X/Relatório.zip")),
            BoardItem(kind: .audio, title: "Gravação", caption: "Reunião"),
            BoardItem(
                kind: .table, title: "T",
                table: TableSnapshot(
                    columns: [.init(name: "Cidade"), .init(name: "Habitantes", kind: .number)], rows: [[.text("Quioto"), .number(1)]])),
            BoardItem(kind: .plot, title: "Onda", plot: PlotSnapshot(expressions: ["a*sin(x)", "x^2"])),
            BoardItem(
                kind: .appLink, title: "A",
                appLink: AppLinkSnapshot(
                    app: .maps, url: URL(string: "https://maps.apple.com/?q=Cristo")!, title: "Cristo", subtitle: "Rio",
                    place: PlaceInfo(latitude: 1, longitude: 2, name: "Corcovado", address: "Parque Nacional"))),
            note,
        ])
        #expect(try document(titled: "L", in: board).fields[.link] == "https://exemplo.com/a\nPágina\nExemplo\nResumo")
        #expect(try document(titled: "R", in: board).fields[.reminder] == "Pagar\naté sexta\nCasa")
        #expect(try document(titled: "M", in: board).fields[.music] == "Canção")
        #expect(try document(titled: "C", in: board).fields[.contact] == "Ana Silva\nAcme\n123\na@b.c")
        #expect(try document(titled: "Com anexo", in: board).fields[.embedded] == "Canção")
        #expect(try document(titled: "F", in: board).fields[.fileReference] == "Relatório.zip\n/Users/ana/Projeto X/Relatório.zip")
        let place = try document(titled: AppLinkApp.maps.displayName, in: board)
        #expect(place.fields[.appLink] == AppLinkApp.maps.displayName)
        #expect(place.fields[.title] == nil, "Mapas sem autoria não expõe título legado, nem na linha do resultado")
        #expect(try document(titled: "T", in: board).fields[.table] == "Cidade\nHabitantes\nQuioto")
        #expect(try document(titled: "Onda", in: board).fields[.plot] == "a*sin(x)\nx^2")
        let audio = try document(titled: "Gravação", in: board)
        #expect(audio.fields == [.title: "Gravação", .caption: "Reunião"], "áudio: só título e legenda")
    }

    @Test func fotoComLegendaEPastaComEtiquetas() throws {
        let board = Board(items: [
            BoardItem(kind: .image, title: "IMG", caption: "Praia", colorTag: .blue),
            BoardItem(kind: .folder, title: "Viagens", tag: "antiga", tags: ["Férias", "2026"]),
        ])
        let photo = try document(titled: "IMG", in: board)
        #expect(photo.fields[.caption] == "Praia")
        #expect(photo.colorTag == .blue)
        let folder = try document(titled: "Viagens", in: board)
        #expect(folder.kind == .card(.folder))
        #expect(folder.fields[.label] == "antiga")
        #expect(folder.fields[.tags] == "Férias\n2026")
        #expect(folder.tags == ["Férias", "2026"])
    }

    @Test func contagemDeTarefasEAnexos() throws {
        let list = ChecklistDocument(
            title: "L",
            sections: [
                ChecklistSection(title: "A", entries: [ChecklistEntry(text: "1", isDone: true), ChecklistEntry(text: "2")]),
                ChecklistSection(title: "B", entries: [ChecklistEntry(text: "3")]),
            ])
        let attachments = [NoteAttachment(fileName: "f", pixelWidth: 1, pixelHeight: 1)]
        let board = Board(items: [
            BoardItem(kind: .checklist, title: "Lista", checklist: list),
            BoardItem(kind: .text, title: "Nota", attachments: attachments), BoardItem(kind: .text, title: "Simples"),
        ])
        let checklist = try document(titled: "Lista", in: board)
        #expect(checklist.openTaskCount == 2)
        #expect(checklist.doneTaskCount == 1)
        #expect(checklist.attachmentCount == 0)
        #expect(try document(titled: "Nota", in: board).attachmentCount == 1)
        let plain = try document(titled: "Simples", in: board)
        #expect(plain.attachmentCount == 0 && plain.openTaskCount == 0 && plain.doneTaskCount == 0)
        let boardDocument = try #require(documents(board).first { $0.kind == .board })
        #expect(boardDocument.openTaskCount == 0 && boardDocument.attachmentCount == 0)
    }

    @Test func campoVazioNaoEntra() throws {
        let doc = try document(titled: "Vazio", in: Board(items: [BoardItem(kind: .text, title: "Vazio", text: "  ", caption: "")]))
        #expect(doc.fields == [.title: "Vazio"])
    }
}

@Suite struct DiagramSearchTests {
    @Test func searchFindsNodeAndEdgeText() async {
        let boardID = BoardID()
        let group = BoardDiagram(
            diagram: Diagram(
                nodes: [.init(id: "A", label: "Alfândega"), .init(id: "B", label: "B")],
                edges: [.init(source: "A", target: "B", label: "tramitação")]))
        let documents = SearchDocument.documents(for: Board(diagrams: [group]), boardID: boardID, boardName: "M", updatedAt: Date())
        #expect(documents.first { $0.kind == .diagram }?.title == "Alfândega", "o título é uma linha só")
        let index = SearchIndex()
        await index.replace(boardID: boardID, documents: documents)
        for term in ["alfandega", "tramitacao"] {
            let hits = await index.search(SearchQuery(parsing: term)).groups.flatMap(\.hits)
            #expect(hits.contains { $0.document.id == .diagram(boardID, group.id) }, "\(term) não achou o diagrama")
        }
    }
}

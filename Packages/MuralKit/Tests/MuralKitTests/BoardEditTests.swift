import Foundation
import Testing

@testable import MuralKit

@Suite("Desfazer e refazer alterações de cartões")
@MainActor
struct BoardEditTests {
    private let folder = BoardItem(kind: .folder, title: "Pasta", position: BoardPoint(x: 100, y: 100))
    private let child: BoardItem
    private let note = BoardItem(kind: .text, title: "Nota", position: BoardPoint(x: 100, y: 400))
    private let sticky = BoardItem(kind: .sticky, title: "Post-it", position: BoardPoint(x: 300, y: 400))
    private let freeText = BoardFreeText(text: "Livre", position: BoardPoint(x: 600, y: 600))

    init() {
        child = BoardItem(kind: .text, title: "Dentro", parentID: folder.id)
    }

    private func makeModel(_ directory: URL? = nil) -> BoardModel {
        let directory =
            directory
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("MuralEdit-\(UUID().uuidString)", isDirectory: true)
        return BoardModel(
            board: Board(items: [folder, child, note, sticky], freeTexts: [freeText]), store: BoardStore(directory: directory),
            persistence: .deferred)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralEdit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Mover e desfazer devolvem a posição e o lugar na lista; refazer leva de novo")
    func moveRoundTrip() throws {
        let model = makeModel()
        let original = model.board
        let before = model.snapshot(itemIDs: [note.id])
        model.move(note.id, to: BoardPoint(x: 900, y: 900))
        let moved = model.board
        let edit = try #require(model.edit(since: before))
        #expect(!edit.changesPresence)

        let redo = try #require(model.revert(edit))
        #expect(model.board == original)
        #expect(model.revert(redo) != nil)
        #expect(model.board == moved)
    }

    @Test("O lugar na lista só volta se o cartão continua onde a alteração o deixou")
    func listPlaceRestoresOnlyWhenUnchanged() throws {
        let model = makeModel()
        let before = model.snapshot(itemIDs: [note.id])
        model.move(note.id, to: BoardPoint(x: 900, y: 900))
        let edit = try #require(model.edit(since: before))
        // Depois, outros cartões sobem por cima e a nota muda de lugar na lista.
        model.move(sticky.id, to: BoardPoint(x: 950, y: 950))
        model.move(folder.id, to: BoardPoint(x: 990, y: 990))
        let order = model.board.items.map(\.id)
        #expect(order.firstIndex(of: note.id) != before.items[note.id]?.index)

        #expect(model.revert(edit) != nil)
        #expect(model.item(id: note.id)?.position == note.position, "a posição continua como a alteração deixou e volta")
        #expect(model.board.items.map(\.id) == order, "o lugar na lista já mudou e fica")
    }

    @Test("Nada mudou: não há o que desfazer")
    func unchangedHasNoEdit() {
        let model = makeModel()
        let before = model.snapshot(itemIDs: [note.id])
        _ = model.setColorTag(nil, for: note.id)
        #expect(model.edit(since: before) == nil)
    }

    @Test("Desfazer volta só o que continua como a alteração deixou")
    func revertKeepsLaterChanges() throws {
        let model = makeModel()
        let before = model.snapshot(itemIDs: [note.id, sticky.id])
        _ = model.arrange([note.id: BoardPoint(x: 10, y: 10), sticky.id: BoardPoint(x: 20, y: 20)])
        _ = model.setColorTag(.red, for: note.id)
        let edit = try #require(model.edit(since: before))
        // Depois da alteração: o post-it foi mexido de novo, e o nome da nota mudou (como uma mudança chegada do iCloud).
        _ = model.arrange([sticky.id: BoardPoint(x: 500, y: 500)])
        _ = model.renameItem(note.id, to: "Nome novo")

        #expect(model.revert(edit) != nil)
        #expect(model.item(id: note.id)?.position == note.position)
        #expect(model.item(id: note.id)?.colorTag == nil)
        #expect(model.item(id: note.id)?.title == "Nome novo")
        #expect(model.item(id: sticky.id)?.position == BoardPoint(x: 500, y: 500))
    }

    @Test("Pôr etiquetas e desfazer devolve as de antes; refazer as põe de novo; as mesmas etiquetas não mudam nada")
    func tagsRoundTrip() throws {
        let model = makeModel()
        let before = model.snapshot(itemIDs: [note.id])
        #expect(model.setTags([" Viagem ", "viagem", "#Praia"], for: note.id))
        #expect(model.item(id: note.id)?.tags == ["Viagem", "Praia"], "chegam normalizadas")
        #expect(!model.setTags(["Viagem", "Praia"], for: note.id))
        let edit = try #require(model.edit(since: before))

        let redo = try #require(model.revert(edit))
        #expect(model.item(id: note.id)?.tags == [])
        #expect(model.revert(redo) != nil)
        #expect(model.item(id: note.id)?.tags == ["Viagem", "Praia"])
    }

    @Test("Marcar um PDF e desfazer devolve os destaques de antes; só PDF aceita; os mesmos destaques não mudam nada")
    func highlightsRoundTrip() throws {
        let pdf = BoardItem(kind: .pdf, title: "PDF", position: BoardPoint(x: 50, y: 50), fileName: "a.pdf")
        let model = BoardModel(
            board: Board(items: [pdf, note]),
            store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("MuralEdit-\(UUID().uuidString)")),
            persistence: .deferred)
        let late = PDFHighlight(page: 2, start: 5, length: 3, text: "depois")
        let early = PDFHighlight(page: 0, start: 1, length: 4, text: String(repeating: "x", count: 200))
        let before = model.snapshot(itemIDs: [pdf.id])

        #expect(model.setHighlights([late, early, PDFHighlight(page: -1, start: 0, length: 1, text: "inválido")], for: pdf.id))
        #expect(model.item(id: pdf.id)?.highlights.map(\.id) == [early.id, late.id], "chegam normalizados e em ordem")
        #expect(model.item(id: pdf.id)?.highlights.first?.text.count == 120)
        #expect(model.board.formatVersion == Board.highlightsFormatVersion)
        #expect(!model.setHighlights([late, early], for: pdf.id), "os mesmos destaques não mudam nada")
        #expect(!model.setHighlights([early], for: note.id), "só cartão de PDF tem destaques")
        let edit = try #require(model.edit(since: before))

        let redo = try #require(model.revert(edit))
        #expect(model.item(id: pdf.id)?.highlights == [])
        #expect(model.revert(redo) != nil)
        #expect(model.item(id: pdf.id)?.highlights.map(\.id) == [early.id, late.id])
    }

    @Test("Apagar uma pasta e desfazer devolve tudo com os mesmos ids e na mesma ordem")
    func deleteFolderRoundTrip() throws {
        let model = makeModel()
        let original = model.board
        let before = model.snapshot(itemIDs: [folder.id], includingContents: true)
        #expect(before.itemIDs == [folder.id, child.id])
        model.delete(folder.id)
        let edit = try #require(model.edit(since: before))
        #expect(edit.changesPresence)

        let redo = try #require(model.revert(edit))
        #expect(model.board == original)
        #expect(model.revert(redo) != nil)
        #expect(model.item(id: folder.id) == nil)
        #expect(model.item(id: child.id) == nil)
    }

    @Test("Desfazer a criação apaga; refazer devolve o cartão com o que ele ganhou depois")
    func createRoundTrip() throws {
        let model = makeModel()
        let created = model.createFolder(named: "Nova")
        let edit = try #require(model.edit(since: .absent(itemIDs: [created.id])))
        let inside = try #require(model.importText("Guardado", into: created.id))

        let redo = try #require(model.revert(edit))
        #expect(model.item(id: created.id) == nil)
        #expect(model.item(id: inside.id) == nil, "a pasta leva o que há nela")
        #expect(redo.before.itemIDs.contains(inside.id))

        #expect(model.revert(redo) != nil)
        #expect(model.item(id: created.id) != nil)
        #expect(model.item(id: inside.id)?.parentID == created.id)
    }

    @Test("Guardar na pasta e tirar dela voltam a pasta, o lugar livre e a posição")
    func folderMovesRoundTrip() throws {
        let model = makeModel()
        let original = model.board
        let into = model.snapshot(itemIDs: [sticky.id])
        model.moveIntoFolder(sticky.id, folderID: folder.id)
        model.placeInFolder(sticky.id, at: BoardPoint(x: 40, y: 50))
        let placed = model.board
        let intoEdit = try #require(model.edit(since: into))

        let out = model.snapshot(itemIDs: [sticky.id])
        model.moveToBoard(sticky.id)
        let outEdit = try #require(model.edit(since: out))

        #expect(model.revert(outEdit) != nil)
        #expect(model.board == placed)
        #expect(model.revert(intoEdit) != nil)
        #expect(model.board == original)
    }

    @Test("A pasta de antes sumiu: o cartão fica onde está, sem pai inexistente")
    func missingParentIsRefused() throws {
        let model = makeModel()
        let out = model.snapshot(itemIDs: [child.id])
        model.moveToBoard(child.id)
        let edit = try #require(model.edit(since: out))
        model.delete(folder.id)

        _ = model.revert(edit)
        #expect(model.item(id: child.id)?.parentID == nil)
    }

    @Test("Cartão apagado volta solto no mural se a pasta dele não existe mais")
    func reinsertedOrphanGoesToBoard() throws {
        let model = makeModel()
        let before = model.snapshot(itemIDs: [child.id])
        model.delete(child.id)
        let edit = try #require(model.edit(since: before))
        model.delete(folder.id)

        #expect(model.revert(edit) != nil)
        let restored = try #require(model.item(id: child.id))
        #expect(restored.parentID == nil)
    }

    @Test("Texto livre: redimensionar, apagar e desfazer")
    func freeTextRoundTrip() throws {
        let model = makeModel()
        let original = model.board
        let resize = model.snapshot(itemIDs: [], freeTextIDs: [freeText.id])
        _ = model.resizeFreeText(freeText.id, to: BoardSize(width: 320, height: 240))
        let resizeEdit = try #require(model.edit(since: resize))
        let delete = model.snapshot(itemIDs: [], freeTextIDs: [freeText.id])
        _ = model.deleteFreeText(freeText.id)
        let deleteEdit = try #require(model.edit(since: delete))

        #expect(model.revert(deleteEdit) != nil)
        #expect(model.freeText(id: freeText.id)?.size == BoardSize(width: 320, height: 240))
        #expect(model.revert(resizeEdit) != nil)
        #expect(model.board == original)
    }

    // MARK: Tinta

    private func inkStroke(_ x: Double = 10) -> InkStroke {
        InkStroke(points: [BoardPoint(x: x, y: 10), BoardPoint(x: x + 30, y: 60)], width: 2, color: .black, tool: .pen)
    }

    @Test("Desenhar e desfazer tira o traço; refazer o devolve")
    func drawnStrokeRoundTrip() throws {
        let model = makeModel()
        let original = model.board
        let stroke = inkStroke()
        #expect(model.addStroke(stroke))
        let drawn = model.board
        let edit = try #require(model.edit(since: .absent(strokeIDs: [stroke.id])))
        #expect(edit.changesPresence)
        #expect(edit.after.stroke(id: stroke.id) == stroke)
        #expect(edit.fileNames.isEmpty, "traço não tem arquivo para segurar")

        let redo = try #require(model.revert(edit))
        #expect(model.board == original)
        #expect(model.board.formatVersion == original.formatVersion, "sem tinta, a versão volta")
        #expect(model.revert(redo) != nil)
        #expect(model.board == drawn)
    }

    @Test("Apagar traços e desfazer devolve cada um ao lugar que tinha na lista")
    func erasedStrokesReturnInPlace() throws {
        let model = makeModel()
        let strokes = (0..<4).map { inkStroke(Double($0) * 50) }
        for stroke in strokes { #expect(model.addStroke(stroke)) }
        let before = model.snapshot(strokeIDs: [strokes[1].id, strokes[3].id])
        #expect(model.removeStrokes(ids: [strokes[1].id, strokes[3].id]))
        let edit = try #require(model.edit(since: before))
        #expect(edit.changesPresence)

        let redo = try #require(model.revert(edit))
        #expect(model.board.ink.map(\.id) == strokes.map(\.id))
        #expect(model.revert(redo) != nil)
        #expect(model.board.ink.map(\.id) == [strokes[0].id, strokes[2].id])
    }

    @Test("Limpar a tinta e desfazer devolve tudo, e o traço desenhado depois continua")
    func clearInkUndoKeepsLaterStroke() throws {
        let model = makeModel()
        let first = inkStroke(10)
        let second = inkStroke(80)
        #expect(model.addStroke(first))
        #expect(model.addStroke(second))
        let before = model.snapshot(strokeIDs: Set(model.board.ink.map(\.id)))
        #expect(model.clearInk())
        let edit = try #require(model.edit(since: before))
        let later = inkStroke(200)
        #expect(model.addStroke(later))

        #expect(model.revert(edit) != nil)
        #expect(model.board.ink.map(\.id) == [first.id, second.id, later.id])
    }

    @Test("Desfazer devolve o traço apagado mesmo que o mural passe do limite de traços")
    func undoMayExceedStrokeLimit() throws {
        let strokes = (0..<Board.maximumInkStrokes).map { inkStroke(Double($0 % 100)) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralEdit-\(UUID().uuidString)")
        let model = BoardModel(board: Board(ink: strokes), store: BoardStore(directory: directory), persistence: .deferred)
        let before = model.snapshot(strokeIDs: [strokes[0].id])
        #expect(model.removeStrokes(ids: [strokes[0].id]))
        let edit = try #require(model.edit(since: before))
        #expect(model.addStroke(inkStroke()), "com um traço a menos, cabe um novo")

        #expect(model.revert(edit) != nil)
        #expect(model.board.ink.count == Board.maximumInkStrokes + 1)
        #expect(model.board.ink.first?.id == strokes[0].id)
        #expect(model.addStroke(inkStroke()) == false, "acima do limite, desenhar continua recusado")
    }

    @Test("Desfazer “Limpar” acima do teto e reabrir o mural: os traços voltam todos, porque só a importação corta no teto")
    func undoneClearAboveLimitSurvivesReopening() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let strokes = (0..<Board.maximumInkStrokes).map { inkStroke(Double($0 % 100)) }
        let store = BoardStore(directory: directory)
        let model = BoardModel(board: Board(ink: strokes), store: store, persistence: .deferred)
        let before = model.snapshot(strokeIDs: Set(strokes.map(\.id)))
        #expect(model.clearInk())
        let edit = try #require(model.edit(since: before))
        let later = inkStroke(200)
        #expect(model.addStroke(later), "com o mural limpo, desenhar volta a valer")
        #expect(model.revert(edit) != nil)
        #expect(model.board.ink.count == Board.maximumInkStrokes + 1)

        try store.save(model.board)
        let reopened = try #require(try store.load())
        #expect(reopened.ink.count == Board.maximumInkStrokes + 1, "abrir o mural não corta a tinta no teto")
        #expect(reopened.ink.last?.id == later.id)
        // A importação, sim, corta: um pacote de fora não passa do teto.
        #expect(BoardImportNormalizer.normalizedInk(reopened.ink).count == Board.maximumInkStrokes)
    }

    @Test("Traço que já saiu por outro caminho não tem o que desfazer")
    func strokeAlreadyGoneHasNothingToRevert() throws {
        let model = makeModel()
        let stroke = inkStroke()
        #expect(model.addStroke(stroke))
        let edit = try #require(model.edit(since: .absent(strokeIDs: [stroke.id])))
        #expect(model.removeStrokes(ids: [stroke.id]))
        let current = model.board

        #expect(model.revert(edit) == nil)
        #expect(model.board == current)
    }

    @Test("Mover um cartão não registra traço nenhum, e citar só cartões continua como antes")
    func itemSnapshotsIgnoreInk() throws {
        let model = makeModel()
        #expect(model.addStroke(inkStroke()))
        let before = model.snapshot(itemIDs: [note.id], freeTextIDs: [freeText.id])
        #expect(before.strokeIDs.isEmpty)
        model.move(note.id, to: BoardPoint(x: 900, y: 900))
        let edit = try #require(model.edit(since: before))
        #expect(edit.changesPresence == false)
        #expect(model.revert(edit) != nil)
        #expect(model.board.ink.count == 1, "desfazer o movimento não mexe na tinta")
    }

    @Test("Mural só para ver: desfazer não muda nada e avisa")
    func readOnlyRefuses() throws {
        let model = makeModel()
        let before = model.snapshot(itemIDs: [note.id])
        model.move(note.id, to: BoardPoint(x: 900, y: 900))
        let edit = try #require(model.edit(since: before))
        let moved = model.board
        model.isReadOnly = true

        #expect(model.revert(edit) == nil)
        #expect(model.board == moved)
        #expect(model.lastError != nil)
    }

    @Test("Arquivo segurado fica no disco até ser solto, e desfazer devolve o cartão com ele")
    func heldFilesSurviveFinalization() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(), store: BoardStore(directory: directory), persistence: .deferred)
        let image = try #require(model.importData(Data([1]), fileExtension: "png", kind: .image, title: "Foto"))
        let url = try #require(model.fileURL(for: image))
        let before = model.snapshot(itemIDs: [image.id])
        model.delete(image.id)
        let edit = try #require(model.edit(since: before))
        #expect(edit.fileNames == Set(image.assetFileNames))
        model.setHeldFiles(edit.fileNames)

        // A gravação sem o cartão não leva o arquivo segurado.
        model.finalizeDeferredDeletions(persistedBoard: model.board)
        #expect(FileManager.default.fileExists(atPath: url.path))

        let redo = try #require(model.revert(edit))
        #expect(model.item(id: image.id) == image)
        model.finalizeDeferredDeletions(persistedBoard: model.board)
        #expect(FileManager.default.fileExists(atPath: url.path))

        // Refazer apaga de novo; solto, o arquivo sai na próxima finalização.
        #expect(model.revert(redo) != nil)
        model.finalizeDeferredDeletions(persistedBoard: model.board)
        #expect(FileManager.default.fileExists(atPath: url.path))
        model.releaseHeldFiles()
        model.finalizeDeferredDeletions(persistedBoard: model.board)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Trocar o conjunto segurado solta o que saiu dele e mantém o resto")
    func replacingHeldFilesReleasesDropped() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(), store: BoardStore(directory: directory), persistence: .deferred)
        let first = try #require(model.importData(Data([1]), fileExtension: "png", kind: .image, title: "Um"))
        let second = try #require(model.importData(Data([2]), fileExtension: "png", kind: .image, title: "Dois"))
        let firstURL = try #require(model.fileURL(for: first))
        let secondURL = try #require(model.fileURL(for: second))
        model.setHeldFiles(Set(first.assetFileNames + second.assetFileNames))
        model.delete(first.id)
        model.delete(second.id)
        model.finalizeDeferredDeletions(persistedBoard: model.board)
        #expect(FileManager.default.fileExists(atPath: firstURL.path))
        #expect(FileManager.default.fileExists(atPath: secondURL.path))

        // Só a entrada do segundo continua no desfazer.
        model.setHeldFiles(Set(second.assetFileNames))
        model.finalizeDeferredDeletions(persistedBoard: model.board)
        #expect(!FileManager.default.fileExists(atPath: firstURL.path))
        #expect(FileManager.default.fileExists(atPath: secondURL.path))
    }
}

@Suite("Título dado pela pessoa")
@MainActor
struct UserTitleTests {
    private func photoModel() -> (BoardModel, BoardItem) {
        let item = BoardItem(kind: .image, title: "IMG_0001")
        let model = BoardModel(
            board: Board(items: [item]),
            store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("MuralTitle-\(UUID().uuidString)")),
            persistence: .deferred)
        return (model, item)
    }

    @Test("Renomear liga a marca e título vazio a desliga")
    func renameTogglesTheMark() throws {
        let (model, item) = photoModel()
        #expect(model.item(id: item.id)?.titleSetByUser == false)
        #expect(model.renameItem(item.id, to: "  Praia  "))
        #expect(model.item(id: item.id)?.title == "Praia")
        #expect(model.item(id: item.id)?.titleSetByUser == true)
        #expect(model.renameItem(item.id, to: "   "))
        #expect(model.item(id: item.id)?.titleSetByUser == false)
        // O nome do arquivo já tinha sido trocado por "Praia": tirar o título deixa a foto sem nome.
        #expect(model.item(id: item.id)?.title == "")
        #expect(!model.renameItem(item.id, to: ""))
    }

    @Test("Tirar o título de foto ou vídeo apaga o texto digitado; post-it sem nome é recusado")
    func clearingMediaTitleRemovesTheTypedText() {
        let (model, photo) = photoModel()
        #expect(!model.renameItem(photo.id, to: ""))
        #expect(model.item(id: photo.id)?.title == "IMG_0001")

        #expect(model.renameItem(photo.id, to: "Praia"))
        #expect(model.renameItem(photo.id, to: ""))
        #expect(model.item(id: photo.id)?.title == "")
        #expect(model.item(id: photo.id)?.titleSetByUser == false)

        let video = BoardItem(kind: .video, title: "MOV_0002")
        let sticky = BoardItem(kind: .sticky, title: "Nota")
        let other = BoardModel(
            board: Board(items: [video, sticky]),
            store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("MuralTitle-\(UUID().uuidString)")),
            persistence: .deferred)
        #expect(other.renameItem(video.id, to: "Festa"))
        #expect(other.renameItem(video.id, to: "  "))
        #expect(other.item(id: video.id)?.title == "")
        #expect(!other.renameItem(sticky.id, to: ""))
        #expect(other.item(id: sticky.id)?.title == "Nota")
    }

    @Test("Dar como título o nome que o cartão já tem também marca o título como da pessoa")
    func sameNameStillMarks() {
        let (model, item) = photoModel()
        #expect(model.renameItem(item.id, to: "IMG_0001"))
        #expect(model.item(id: item.id)?.titleSetByUser == true)
    }

    @Test("A marca vai e volta no JSON, e cartão sem a chave lê como sem título da pessoa")
    func jsonRoundTrip() throws {
        var item = BoardItem(kind: .image, title: "Foto")
        let plain = try JSONEncoder().encode(item)
        #expect(!String(decoding: plain, as: UTF8.self).contains("titleSetByUser"))
        #expect(try JSONDecoder().decode(BoardItem.self, from: plain).titleSetByUser == false)
        item.titleSetByUser = true
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(BoardItem.self, from: data).titleSetByUser)
    }

    @Test("A marca é um campo compartilhado: viaja com o título")
    func markIsShared() {
        #expect(SharedFieldPolicy.scope(of: .titleSetByUser) == .shared)
    }

    @Test("Desfazer o título dado a uma foto devolve também a marca, e o cartão volta a ser o de antes")
    func undoRestoresTheMark() throws {
        let (model, item) = photoModel()
        let before = model.snapshot(itemIDs: [item.id])
        #expect(model.renameItem(item.id, to: "Praia"))
        let edit = try #require(model.edit(since: before))

        #expect(model.revert(edit) != nil)
        #expect(model.item(id: item.id) == item)
    }

    @Test("Só foto e vídeo ganham a marca: renomear outro cartão muda só o título")
    func onlyMediaIsMarked() {
        let note = BoardItem(kind: .text, title: "Nota", text: "Corpo")
        let model = BoardModel(
            board: Board(items: [note]),
            store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("MuralTitle-\(UUID().uuidString)")),
            persistence: .deferred)

        #expect(model.renameItem(note.id, to: "Lembrete"))
        #expect(model.item(id: note.id)?.titleSetByUser == false)
        #expect(!model.renameItem(note.id, to: "Lembrete"), "o mesmo nome não muda nada")
        #expect(!model.renameItem(note.id, to: "  "), "nome vazio não apaga o título de uma nota")
    }
}

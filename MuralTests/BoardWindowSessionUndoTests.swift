import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Desfazer e refazer na sessão do mural")
@MainActor
struct BoardWindowSessionUndoTests {
    /// Um mural pronto, com o desfazer de uma janela de mentira e alguns cartões de cada tipo.
    private struct Fixture {
        let directory: URL
        let route: BoardRoute
        let session: BoardWindowSession
        let model: BoardModel
        let undo: UndoManager
        let note: BoardItem
        let sticky: BoardItem
        let folder: BoardItem
        let inner: BoardItem
        let freeText: BoardFreeText
    }

    private static let inkSuite = "MuralUndoInkTests"

    /// - Parameters:
    ///   - draft: abre o rascunho de boas-vindas em vez de um mural salvo.
    ///   - faults: pontos em que a biblioteca falha de propósito (a promoção do rascunho, por exemplo).
    private func makeFixture(draft: Bool = false, faults: Set<BoardLibraryFaultPoint> = []) async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralUndo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(
            rootDirectory: directory, faultInjection: BoardLibraryFaultInjection(points: faults))
        let route =
            draft
            ? BoardRoute.welcomeDraft(try await library.bootstrap().stableWelcomeID)
            : try await library.createNamedBoard("Desfazer")
        // As preferências da caixa de ferramentas ficam numa suíte só destes testes, zerada a cada mural: escolher o lápis não
        // grava `inkLastTool` nas preferências do app.
        let inkDefaults = try #require(UserDefaults(suiteName: Self.inkSuite))
        inkDefaults.removePersistentDomain(forName: Self.inkSuite)
        let session = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: library), inkDefaults: inkDefaults)
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let target = session.restoreTarget ?? .zero
        let reached = CanvasScrollMetrics(
            contentOffset: target, containerSize: metrics.containerSize, contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
        let model = try #require(session.model)
        let note = try #require(model.importText("Nota", as: .text))
        let sticky = model.createSticky()
        let folder = model.createFolder(named: "Pasta")
        let inner = model.createSticky(into: folder.id)
        let freeText = model.createFreeText("Livre")
        session.captureBoardIfNeeded()
        let undo = UndoManager()
        // Cada ação do teste é um grupo, como um evento da interface.
        undo.groupsByEvent = false
        session.undoManager = undo
        return Fixture(
            directory: directory, route: route, session: session, model: model, undo: undo, note: note, sticky: sticky,
            folder: folder, inner: inner, freeText: freeText)
    }

    /// Faz a ação num grupo de desfazer, desfaz (o mural volta a ser o de antes, por inteiro) e refaz (volta a ser o de depois).
    private func expectRoundTrip(
        _ fixture: Fixture, named name: String, sourceLocation: SourceLocation = #_sourceLocation, _ action: () -> Void
    ) {
        let before = fixture.model.board
        fixture.undo.beginUndoGrouping()
        action()
        fixture.undo.endUndoGrouping()
        expectUndoRedo(fixture, from: before, named: name, sourceLocation: sourceLocation)
    }

    /// O mesmo de `expectRoundTrip` para uma ação que espera (importações).
    private func expectAsyncRoundTrip(
        _ fixture: Fixture, named name: String, sourceLocation: SourceLocation = #_sourceLocation, _ action: () async -> Void
    ) async {
        let before = fixture.model.board
        fixture.undo.beginUndoGrouping()
        await action()
        fixture.undo.endUndoGrouping()
        expectUndoRedo(fixture, from: before, named: name, sourceLocation: sourceLocation)
    }

    /// Depois de uma ação já feita num grupo: desfazer volta ao mural `before`, refazer volta ao de depois.
    private func expectUndoRedo(_ fixture: Fixture, from before: Board, named name: String, sourceLocation: SourceLocation) {
        let after = fixture.model.board
        #expect(after != before, "a ação mudou o mural", sourceLocation: sourceLocation)
        #expect(fixture.undo.canUndo, sourceLocation: sourceLocation)
        #expect(fixture.undo.undoActionName == name, sourceLocation: sourceLocation)

        fixture.undo.undo()
        #expect(fixture.model.board == before, "desfazer devolve o mural de antes", sourceLocation: sourceLocation)
        #expect(fixture.undo.redoActionName == name, sourceLocation: sourceLocation)

        fixture.undo.redo()
        #expect(fixture.model.board == after, "refazer devolve o mural de depois", sourceLocation: sourceLocation)
        #expect(fixture.undo.undoActionName == name, sourceLocation: sourceLocation)
    }

    @Test("Mover um cartão volta a posição e o lugar na lista")
    func moveOne() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let order = fixture.model.board.items.map(\.id)
        expectRoundTrip(fixture, named: "Mover") {
            fixture.session.move(fixture.note.id, to: BoardPoint(x: 2_000, y: 1_500))
        }
        fixture.undo.undo()
        #expect(fixture.model.board.items.map(\.id) == order, "o cartão movido volta a ficar embaixo de quem estava por cima")
    }

    @Test("Mover em grupo, pelas setas ou pelo arrasto, desfaz o grupo inteiro de uma vez")
    func moveGroupAndNudge() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.session.select([fixture.note.id, fixture.sticky.id])
        expectRoundTrip(fixture, named: "Mover") {
            #expect(fixture.session.nudgeSelection(by: CGSize(width: 10, height: 0)))
        }
        let origins = [fixture.note.id: fixture.note.position, fixture.sticky.id: fixture.sticky.position]
        let current = origins.mapValues { BoardPoint(x: $0.x + 10, y: $0.y) }
        expectRoundTrip(fixture, named: "Mover") {
            fixture.session.moveGroup(from: current, to: current.mapValues { BoardPoint(x: $0.x + 300, y: $0.y + 200) })
        }
    }

    @Test("Redimensionar cartão e texto livre volta o tamanho (e a posição, ao puxar outro canto)")
    func resize() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resize(fixture.sticky.id, to: BoardSize(width: 300, height: 200))
        }
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resize(fixture.sticky.id, to: BoardSize(width: 400, height: 220), at: BoardPoint(x: 40, y: 40))
        }
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resizeFreeText(fixture.freeText.id, to: BoardSize(width: 320, height: 240))
        }
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resizeFreeText(
                fixture.freeText.id, to: BoardSize(width: 300, height: 260), at: BoardPoint(x: 50, y: 60))
        }
        expectRoundTrip(fixture, named: "Mover") {
            fixture.session.moveFreeText(fixture.freeText.id, to: BoardPoint(x: 1_200, y: 900))
        }
    }

    @Test("Texto livre: alinhar entra no desfazer; texto longo e caixa estreita fazem a caixa crescer em altura, sem encolher a letra")
    func freeTextAlignmentAndGrowth() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let id = fixture.freeText.id
        expectRoundTrip(fixture, named: "Alinhamento") {
            fixture.session.setFreeTextAlignment(id, .trailing)
        }
        #expect(fixture.model.freeText(id: id)?.alignment == .trailing)
        #expect(fixture.model.freeText(id: id)?.size == nil, "texto curto na caixa padrão não grava tamanho")

        // Um texto que não cabe nos 120 de altura da caixa padrão com a letra de 15 pontos, e que estreito cabe no teto da altura.
        let long = String(repeating: "palavra ", count: 24).trimmingCharacters(in: .whitespaces)
        try #require(BoardFreeTextView.fittedHeight(of: long, width: BoardLayout.freeTextSize.width) > BoardLayout.freeTextSize.height)
        try #require(BoardFreeTextView.fittedHeight(of: long, width: 120) <= BoardLayout.maximumFreeTextSize.height)
        fixture.session.updateFreeText(id, text: long)
        let grown = BoardLayout.size(of: try #require(fixture.model.freeText(id: id)))
        #expect(grown.width == BoardLayout.freeTextSize.width, "a largura escolhida não muda")
        #expect(grown.height > BoardLayout.freeTextSize.height)
        #expect(grown.height >= BoardFreeTextView.fittedHeight(of: long, width: grown.width))

        // Estreitar pelo menu: a altura acompanha o texto, e desfazer devolve largura e altura de antes.
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resizeFreeText(id, to: BoardSize(width: 120, height: 120))
        }
        let narrow = BoardLayout.size(of: try #require(fixture.model.freeText(id: id)))
        #expect(narrow.width == 120)
        #expect(narrow.height > grown.height)
        #expect(narrow.height >= BoardFreeTextView.fittedHeight(of: long, width: 120))
    }

    @Test("Cor de um cartão e da seleção voltam à de antes")
    func color() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        expectRoundTrip(fixture, named: "Mudar Cor") {
            fixture.session.setColorTag(.red, for: fixture.note.id)
        }
        fixture.session.select([fixture.note.id, fixture.sticky.id])
        expectRoundTrip(fixture, named: "Mudar Cor") {
            fixture.session.colorSelection(.blue)
        }
        expectRoundTrip(fixture, named: "Remover Cor") {
            fixture.session.colorSelection(nil)
        }
    }

    @Test("Editar etiquetas grava normalizado; desfazer volta a vazio, refazer devolve")
    func editTags() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        expectRoundTrip(fixture, named: "Editar Etiquetas") {
            fixture.session.setTags(["Viagem", "trabalho"], for: fixture.note.id)
        }
        #expect(fixture.model.item(id: fixture.note.id)?.tags == TagName.normalize(["Viagem", "trabalho"]))
    }

    @Test("Guardar na pasta, tirar dela e soltar dentro dela voltam a pasta e o lugar")
    func folders() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        // Cada volta termina refeita: a seguinte parte do estado que a anterior deixou.
        expectRoundTrip(fixture, named: "Mover para a Pasta") {
            fixture.session.moveIntoFolder(fixture.note.id, folderID: fixture.folder.id)
        }
        expectRoundTrip(fixture, named: "Mover") {
            fixture.session.placeInFolder(fixture.inner.id, at: BoardPoint(x: 80, y: 120))
        }
        expectRoundTrip(fixture, named: "Mover para o Mural") {
            fixture.session.moveUp(fixture.note.id)
        }
        expectRoundTrip(fixture, named: "Mover para o Mural") {
            fixture.session.moveToBoard(fixture.inner.id)
        }
        let origins = [fixture.sticky.id: fixture.sticky.position]
        expectRoundTrip(fixture, named: "Mover para a Pasta") {
            fixture.session.moveGroupIntoFolder(from: origins, folderID: fixture.folder.id)
        }
    }

    @Test("Renomear pasta e cartão e editar a legenda voltam o texto de antes")
    func names() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        expectRoundTrip(fixture, named: "Renomear") {
            fixture.session.renameFolder(fixture.folder.id, to: "Arquivo")
        }
        expectRoundTrip(fixture, named: "Renomear") {
            fixture.session.renameItem(fixture.note.id, to: "Lembrete")
        }
        expectRoundTrip(fixture, named: "Editar Legenda") {
            fixture.session.setCaption("Uma legenda", for: fixture.note.id)
        }
        fixture.undo.undo()
        #expect(fixture.session.captionDraft(for: fixture.note.id).isEmpty, "o rascunho não devolve a legenda desfeita")
        fixture.session.commitCaptionDrafts()
        #expect(fixture.model.item(id: fixture.note.id)?.caption == nil)
    }

    @Test("Desfazer o que veio depois volta só o que ainda está como a ação deixou")
    func laterChangesSurvive() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.undo.beginUndoGrouping()
        fixture.session.move(fixture.note.id, to: BoardPoint(x: 2_000, y: 1_500))
        fixture.undo.endUndoGrouping()
        // Como uma mudança chegada do iCloud: muda a cor da nota, sem passar pelo desfazer.
        _ = fixture.model.setColorTag(.green, for: fixture.note.id)

        fixture.undo.undo()
        #expect(fixture.model.item(id: fixture.note.id)?.position == fixture.note.position)
        #expect(fixture.model.item(id: fixture.note.id)?.colorTag == .green)
    }

    @Test("Sem nada que ainda possa voltar, desfazer avisa e não registra refazer")
    func nothingLeftToUndoWarns() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.undo.beginUndoGrouping()
        fixture.session.moveFreeText(fixture.freeText.id, to: BoardPoint(x: 1_200, y: 900))
        fixture.undo.endUndoGrouping()
        // Como uma mudança chegada do iCloud: o texto livre muda de lugar de novo, sem passar pelo desfazer.
        _ = fixture.model.moveFreeText(fixture.freeText.id, to: BoardPoint(x: 1_500, y: 1_100))
        #expect(fixture.model.lastError == nil)

        fixture.undo.undo()
        #expect(fixture.model.freeTexts.first { $0.id == fixture.freeText.id }?.position == BoardPoint(x: 1_500, y: 1_100))
        #expect(!fixture.undo.canRedo)
        #expect(fixture.model.lastError?.contains("Nada para desfazer") == true)
    }

    @Test("Publicar a legenda em rascunho entra no desfazer como editar a legenda")
    func captionDraftCommitIsUndoable() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.session.setCaptionDraft("Legenda da página", for: fixture.note.id)
        expectRoundTrip(fixture, named: "Editar Legenda") {
            fixture.session.commitCaptionDrafts()
        }
        fixture.undo.undo()
        fixture.session.commitCaptionDrafts()
        #expect(fixture.model.item(id: fixture.note.id)?.caption == nil, "o rascunho acompanha a legenda desfeita")
    }

    @Test("Desfazer uma entrada de outra aba traz a aba dela para a frente")
    func revealsOwnerTab() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var revealed = 0
        fixture.session.revealForUndo = { revealed += 1 }
        fixture.undo.beginUndoGrouping()
        fixture.session.setColorTag(.red, for: fixture.note.id)
        fixture.undo.endUndoGrouping()
        fixture.undo.undo()
        #expect(revealed == 1)
    }

    @Test("Criar pasta, lembretes e texto colado: desfazer apaga, refazer devolve")
    func createRoundTrip() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        expectRoundTrip(fixture, named: "Colar no Mural") {
            fixture.session.importPastedText("Texto colado", into: nil)
        }
        expectRoundTrip(fixture, named: "Adicionar Lembretes") {
            fixture.session.addReminders([ReminderSnapshot(identifier: "um", title: "Comprar pão")])
        }
        expectRoundTrip(fixture, named: "Nova Pasta de Cartões") {
            _ = fixture.session.createFolder(named: "Projetos")
        }
        fixture.undo.undo()
        #expect(fixture.session.path.isEmpty, "a pasta desfeita sai do caminho aberto")
    }

    @Test("Texto e links colados: uma entrada por importação, desfazer apaga e refazer devolve")
    func pastedImportsRoundTrip() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        await expectAsyncRoundTrip(fixture, named: "Importar Texto") {
            await fixture.session.importPasted(.text("Um texto colado"), into: nil, animation: nil)
        }
        let links = [
            LinkDraft(url: try #require(URL(string: "https://example.com/um"))),
            LinkDraft(url: try #require(URL(string: "https://example.com/dois"))),
        ]
        let count = fixture.model.board.items.count
        await expectAsyncRoundTrip(fixture, named: "Importar Links") {
            await fixture.session.importPasted(.links(links), into: nil, animation: nil)
        }
        #expect(fixture.model.board.items.count == count + 2, "os dois links entraram numa entrada só")
    }

    @Test("Importar arquivos é uma entrada; o arquivo fica segurado para refazer e sai quando o refazer é descartado")
    func fileImportHoldsFilesForRedo() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let source = fixture.directory.appendingPathComponent("Fonte", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let picked = [source.appendingPathComponent("um.png"), source.appendingPathComponent("dois.png")]
        for (index, url) in picked.enumerated() { try Data([UInt8(index), 1, 2]).write(to: url) }
        let existing = Set(fixture.model.board.items.map(\.id))

        fixture.session.beginFileImport()
        await expectAsyncRoundTrip(fixture, named: "Importar Arquivos") {
            await fixture.session.importFiles(from: picked)
        }
        let imported = fixture.model.board.items.filter { !existing.contains($0.id) }
        #expect(imported.count == 2)
        let urls = try imported.map { try #require(fixture.model.fileURL(for: $0)) }
        fixture.session.captureBoardIfNeeded()
        await fixture.session.flushAndPrepareToLeave()

        // Desfeita, a importação sai do mural gravado, mas os arquivos ficam para refazer.
        fixture.undo.undo()
        await fixture.session.flushAndPrepareToLeave()
        #expect(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })

        // Uma ação nova descarta o refazer: os arquivos ficam sem entrada que os devolva e saem.
        fixture.undo.beginUndoGrouping()
        fixture.session.move(fixture.note.id, to: BoardPoint(x: 2_000, y: 1_500))
        fixture.undo.endUndoGrouping()
        #expect(!fixture.undo.canRedo)
        await fixture.session.flushAndPrepareToLeave()
        #expect(urls.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test("Card e texto livre novos entram no desfazer com o que foi escrito; vazios ou cancelados não deixam entrada")
    func createWithContent() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let empty = try #require(fixture.session.createCard(.sticky))
        fixture.session.finishEditing()
        #expect(fixture.model.item(id: empty) == nil)
        fixture.session.setNavigation(path: [], filter: nil)
        let cancelled = try #require(fixture.session.createFreeText())
        fixture.session.deleteFreeText(cancelled)
        #expect(!fixture.undo.canUndo, "nada foi criado de fato")

        fixture.session.setNavigation(path: [], filter: nil)
        expectRoundTrip(fixture, named: "Nova Nota Adesiva") {
            guard let id = fixture.session.createCard(.sticky) else { return }
            fixture.session.setNoteDraft(NoteDraft(text: "Escrito"), for: id)
            fixture.session.finishEditing()
        }
        fixture.session.setNavigation(path: [], filter: nil)
        expectRoundTrip(fixture, named: "Novo Texto") {
            guard let id = fixture.session.createFreeText() else { return }
            fixture.session.updateFreeText(id, text: "Olá")
        }
    }

    @Test("O rascunho da nota vai ao mural e ao disco depois de uma pausa na digitação, sem sair da edição nem entrar no desfazer")
    func noteDraftIsSavedAfterATypingPause() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let id = fixture.note.id
        session.beginEditing(id)
        var draft = NoteDraft(item: fixture.note)
        draft.text = "Texto que não pode sumir se o app cair"
        session.setNoteDraft(draft, for: id)
        #expect(fixture.model.item(id: id)?.text != draft.text, "até a pausa, só no rascunho")

        await waitUntil("o rascunho chegar ao mural") { fixture.model.item(id: id)?.text == draft.text }
        #expect(session.editingItemID == id, "a edição continua aberta")
        #expect(session.noteDrafts[id] == draft, "o rascunho continua sendo o texto sob o cursor")
        #expect(!fixture.undo.canUndo, "a pausa não deixa entrada de desfazer")
        // No disco sem concluir a edição: o que sobraria de um app que caiu.
        let library = BoardLibrary(rootDirectory: fixture.directory)
        await waitUntil("o texto chegar ao disco") {
            (try? await library.readBoard(fixture.route))?.item(id: id)?.text == draft.text
        }

        session.finishEditing()
        #expect(session.noteDrafts[id] == nil)
        #expect(!fixture.undo.canUndo, "concluir uma nota existente continua sem entrada, como antes")
    }

    @Test("Apagar a seleção e um texto livre devolve tudo de uma vez, com os mesmos ids e na mesma ordem")
    func deleteRoundTrip() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.session.select([fixture.note.id, fixture.folder.id])
        expectRoundTrip(fixture, named: "Apagar Cartões") {
            fixture.session.deleteSelection()
        }
        #expect(fixture.model.item(id: fixture.inner.id) == nil, "a pasta apagada leva o que há nela")
        fixture.undo.undo()
        #expect(fixture.model.item(id: fixture.inner.id)?.parentID == fixture.folder.id)

        expectRoundTrip(fixture, named: "Apagar Pasta") {
            fixture.session.delete(fixture.folder.id)
        }
        expectRoundTrip(fixture, named: "Apagar Texto") {
            fixture.session.deleteFreeText(fixture.freeText.id)
        }
    }

    @Test("O arquivo do cartão apagado fica no disco enquanto der para desfazer e sai quando a sessão fecha")
    func deletedFileSurvivesUntilClose() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let image = try #require(
            fixture.model.importData(Data([1, 2, 3]), fileExtension: "png", kind: .image, title: "Foto"))
        let url = try #require(fixture.model.fileURL(for: image))
        fixture.session.captureBoardIfNeeded()
        await fixture.session.flushAndPrepareToLeave()

        fixture.undo.beginUndoGrouping()
        fixture.session.delete(image.id)
        fixture.undo.endUndoGrouping()
        #expect(fixture.undo.undoActionName == "Apagar Cartão")
        // A gravação sem o cartão não leva o arquivo: ainda dá para desfazer.
        await fixture.session.flushAndPrepareToLeave()
        #expect(FileManager.default.fileExists(atPath: url.path))

        fixture.undo.undo()
        #expect(fixture.model.item(id: image.id) == image)
        await fixture.session.flushAndPrepareToLeave()
        #expect(FileManager.default.fileExists(atPath: url.path))

        fixture.undo.redo()
        #expect(fixture.model.item(id: image.id) == nil)
        await fixture.session.flushAndPrepareToLeave()
        #expect(FileManager.default.fileExists(atPath: url.path))

        // Fechada a sessão, o histórico acaba e o arquivo sem cartão sai do pacote.
        await fixture.session.handleWindowWillClose()
        #expect(!fixture.undo.canUndo)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Fechar a sessão tira as entradas dela do desfazer da janela")
    func closingEndsHistory() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let state = UndoState(undoManager: fixture.undo)
        fixture.undo.beginUndoGrouping()
        fixture.session.move(fixture.note.id, to: BoardPoint(x: 2_000, y: 1_500))
        fixture.undo.endUndoGrouping()
        #expect(state.canUndo && state.undoActionName == "Mover")

        await fixture.session.handleWindowWillClose()
        #expect(fixture.session.isClosed)
        #expect(!fixture.undo.canUndo)
        #expect(!state.canUndo, "a barra sabe que as entradas da aba fechada saíram")
        fixture.undo.undo()
        #expect(fixture.model.item(id: fixture.note.id)?.position == BoardPoint(x: 2_000, y: 1_500))
    }

    /// Importa uma imagem, grava, apaga pelo desfazer e grava de novo: o arquivo fica no disco, segurado pelo desfazer.
    private func deleteHeldImage(_ fixture: Fixture) async throws -> (item: BoardItem, url: URL) {
        let image = try #require(
            fixture.model.importData(Data([1, 2, 3]), fileExtension: "png", kind: .image, title: "Foto"))
        let url = try #require(fixture.model.fileURL(for: image))
        fixture.session.captureBoardIfNeeded()
        await fixture.session.flushAndPrepareToLeave()
        fixture.undo.beginUndoGrouping()
        fixture.session.delete(image.id)
        fixture.undo.endUndoGrouping()
        await fixture.session.flushAndPrepareToLeave()
        #expect(FileManager.default.fileExists(atPath: url.path), "segurado pelo desfazer")
        return (image, url)
    }

    @Test("Com mais apagares que o limite do desfazer, só os arquivos das últimas entradas ficam segurados")
    func heldFilesFollowUndoLimit() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        #expect(fixture.undo.levelsOfUndo == BoardWindowSession.undoLevels)
        var images: [(item: BoardItem, url: URL)] = []
        for index in 0...BoardWindowSession.undoLevels {
            let image = try #require(
                fixture.model.importData(Data([UInt8(index)]), fileExtension: "png", kind: .image, title: "Foto \(index)"))
            images.append((image, try #require(fixture.model.fileURL(for: image))))
        }
        fixture.session.captureBoardIfNeeded()
        await fixture.session.flushAndPrepareToLeave()

        for image in images {
            fixture.undo.beginUndoGrouping()
            fixture.session.delete(image.item.id)
            fixture.undo.endUndoGrouping()
        }
        await fixture.session.flushAndPrepareToLeave()
        #expect(!FileManager.default.fileExists(atPath: images[0].url.path), "a entrada mais antiga saiu da pilha")
        for image in images.dropFirst() {
            #expect(FileManager.default.fileExists(atPath: image.url.path))
        }
        // As que ficaram ainda devolvem o cartão com o arquivo.
        fixture.undo.undo()
        #expect(fixture.model.item(id: images[BoardWindowSession.undoLevels].item.id) != nil)
    }

    @Test("Com o agrupamento por evento da janela, acabar o histórico no mesmo evento da ação não deixa entrada para trás")
    func endingHistoryWithEventGroupOpen() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        // Como na janela de verdade: o grupo abre sozinho na primeira entrada e fecha no fim do evento.
        fixture.undo.groupsByEvent = true
        fixture.session.move(fixture.note.id, to: BoardPoint(x: 2_000, y: 1_500))
        fixture.session.delete(fixture.sticky.id)
        #expect(fixture.undo.groupingLevel > 0, "o grupo do evento ainda está aberto")

        fixture.session.endUndoHistory()
        // O fim do evento fecha o grupo automático; aqui, à mão, porque o teste não passa pelo laço de eventos do app.
        if fixture.undo.groupingLevel > 0 { fixture.undo.endUndoGrouping() }
        #expect(!fixture.undo.canUndo, "o grupo fechado não traz de volta entradas da sessão")
        #expect(!fixture.undo.canRedo)
    }

    @Test("Acabar o histórico apaga o arquivo segurado sem esperar outra gravação")
    func endingHistoryCleansWithoutNewWrite() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (_, url) = try await deleteHeldImage(fixture)

        await fixture.session.endUndoHistory()?.value
        #expect(!fixture.undo.canUndo)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Salvar o rascunho não leva ao mural salvo o arquivo de um cartão apagado nele")
    func promotedDraftDropsDeletedFile() async throws {
        let fixture = try await makeFixture(draft: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (image, _) = try await deleteHeldImage(fixture)
        let fileName = try #require(image.fileName)

        let promoted = try #require(await fixture.session.promoteDraft(named: "Promovido"))
        guard case .saved(let id) = promoted else {
            Issue.record("a promoção devolve um mural salvo")
            return
        }
        let library = BoardLibrary(rootDirectory: fixture.directory)
        let repository = try await library.repository(for: promoted)
        let package = await repository.packageURL(for: id)
        let copied = package.appendingPathComponent("Items", isDirectory: true).appendingPathComponent(fileName)
        #expect(!FileManager.default.fileExists(atPath: copied.path), "o mural salvo não tem arquivo sem cartão")
        #expect(try #require(try await library.open(promoted)).board.item(id: image.id) == nil)
    }

    @Test("Dois pedidos de salvar o rascunho ao mesmo tempo dão um mural salvo só, sem erro")
    func concurrentPromotionsSaveOnce() async throws {
        let fixture = try await makeFixture(draft: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let library = BoardLibrary(rootDirectory: fixture.directory)
        let savedBefore = try await library.listSaved().count
        let session = fixture.session

        // Dois ⌘S seguidos: o segundo chega com o primeiro esperando a gravação ou a cópia.
        let first = Task { await session.promoteDraft(named: "Promovido") }
        let second = Task { await session.promoteDraft(named: "Promovido") }
        let routes = [await first.value, await second.value].compactMap(\.self)

        #expect(routes.count == 1, "só um dos pedidos promove o rascunho")
        #expect(session.error == nil, "o segundo pedido não vira erro falso")
        #expect(try await library.listSaved().count == savedBefore + 1, "um mural salvo só")
    }

    @Test("Uma edição feita durante a cópia do rascunho é recusada ou entra no mural salvo, nunca some")
    func editDuringPromotionIsNeverLost() async throws {
        let fixture = try await makeFixture(draft: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let promotion = Task { await session.promoteDraft(named: "Promovido") }

        // A gravação de saída vem antes da cópia e grava de novo o que mudar enquanto roda (e logo depois); o risco é o que muda
        // durante a cópia. O laço cede a vez a cada volta, então vê a gravação começar e acabar; algumas voltas depois dela a
        // promoção já passou à cópia, e a partir daí ele tenta editar a cada passo, como a pessoa faria.
        var sawLeaveFlush = false
        var quietTurns = 0
        var attemptsAfterFlush = 0
        var accepted: [UUID] = []
        var turns = 0
        while turns < 200_000, !session.isClosed, session.error == nil, accepted.count < 20 {
            turns += 1
            if session.isSaving {
                sawLeaveFlush = true
                quietTurns = 0
            } else if sawLeaveFlush {
                quietTurns += 1
            }
            if quietTurns > 10 {
                attemptsAfterFlush += 1
                if let note = fixture.model.importText("Durante a cópia") {
                    // O `RootView` faz isto a cada mudança do mural.
                    session.captureBoardIfNeeded()
                    accepted.append(note.id)
                }
            }
            await Task.yield()
        }

        let promoted = try #require(await promotion.value)
        #expect(sawLeaveFlush && attemptsAfterFlush > 0, "o teste chegou a editar depois da gravação de saída")
        let saved = try #require(try await BoardLibrary(rootDirectory: fixture.directory).open(promoted))
        for id in accepted {
            #expect(saved.board.item(id: id) != nil, "a edição aceita durante a cópia está no mural salvo")
        }
    }

    /// Cede a vez até a promoção passar da gravação de saída à cópia do rascunho (algumas voltas depois de a gravação acabar,
    /// como em `editDuringPromotionIsNeverLost`). Falso se ela fechou a janela ou falhou antes disso.
    private func reachDraftCopy(_ session: BoardWindowSession) async -> Bool {
        var sawLeaveFlush = false
        var quietTurns = 0
        for _ in 0..<200_000 {
            guard !session.isClosed, session.error == nil else { return false }
            if session.isSaving {
                sawLeaveFlush = true
                quietTurns = 0
            } else if sawLeaveFlush {
                quietTurns += 1
            }
            if quietTurns > 10 { return true }
            await Task.yield()
        }
        return false
    }

    private static let promotionNotice = "O rascunho está sendo salvo. Aguarde terminar para editar."

    @Test("Texto digitado numa nota aberta ou numa legenda durante a promoção entra no mural salvo ou é recusado com aviso")
    func typingDuringPromotionIsNeverLost() async throws {
        let fixture = try await makeFixture(draft: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let noteID = fixture.note.id
        session.beginEditing(noteID)
        var typed = session.noteDraft(for: noteID)
        typed.text = "Antes"
        session.setNoteDraft(typed, for: noteID)

        let promotion = Task { await session.promoteDraft(named: "Promovido") }
        let reachedCopy = await reachDraftCopy(session)
        // A pessoa continua escrevendo na nota que estava aberta e na legenda de outro cartão.
        fixture.model.lastError = nil
        typed.text = "Durante"
        session.setNoteDraft(typed, for: noteID)
        let noteRefused = fixture.model.lastError == Self.promotionNotice
        fixture.model.lastError = nil
        session.setCaptionDraft("Legenda durante", for: fixture.sticky.id)
        let captionRefused = fixture.model.lastError == Self.promotionNotice

        let promoted = try #require(await promotion.value)
        #expect(reachedCopy, "o teste escreveu durante a cópia")
        let saved = try #require(try await BoardLibrary(rootDirectory: fixture.directory).open(promoted))
        let savedText = saved.board.item(id: noteID)?.text
        #expect(
            savedText == "Durante" || (noteRefused && savedText == "Antes"),
            "o texto da nota está no mural salvo, ou foi recusado com aviso depois de o de antes ser salvo")
        #expect(
            saved.board.item(id: fixture.sticky.id)?.caption == "Legenda durante" || captionRefused,
            "a legenda está no mural salvo, ou foi recusada com aviso")
    }

    @Test("A promoção que falha devolve a edição, o ⌘S e o aviso que havia antes dela")
    func failedPromotionRestoresEditing() async throws {
        let fixture = try await makeFixture(draft: true, faults: [.beforePromotionPublish])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let actions = FocusedBoardActions()
        actions.session = session
        fixture.model.lastError = "Aviso anterior"
        #expect(actions.canSaveDraft)

        let promotion = Task { await session.promoteDraft(named: "Promovido") }
        let reachedCopy = await reachDraftCopy(session)
        let refusedDuringCopy = fixture.model.importText("Durante a cópia") == nil
        let route = await promotion.value

        #expect(route == nil)
        #expect(reachedCopy && refusedDuringCopy, "durante a cópia o mural não aceitava edição")
        #expect(session.error?.hasPrefix("Não foi possível salvar o rascunho") == true)
        #expect(fixture.model.lastError == "Aviso anterior", "o aviso da edição recusada não esconde o erro da promoção")
        #expect(!fixture.model.isReadOnly && session.canEdit && session.acceptsNewContent)
        #expect(actions.canSaveDraft, "o ⌘S volta a valer")
        #expect(fixture.model.importText("Depois da falha") != nil, "o mural volta a aceitar edição")
    }

    // MARK: Tinta

    private static func stroke(at x: Double, tool: InkTool = .pen) -> InkStroke {
        InkStroke(
            points: [BoardPoint(x: x, y: 40), BoardPoint(x: x + 60, y: 70), BoardPoint(x: x + 120, y: 50)],
            width: tool.defaultWidth, color: .black, tool: tool)
    }

    @Test("Desenhar, apagar uma passada e limpar a tinta entram no desfazer com os nomes do menu, devolvendo a ordem")
    func inkUndo() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let first = Self.stroke(at: 0)
        let second = Self.stroke(at: 300, tool: .highlighter)
        let third = Self.stroke(at: 600, tool: .marker)
        #expect(fixture.session.canDraw)

        expectRoundTrip(fixture, named: "Desenhar") { fixture.session.addStroke(first) }
        for stroke in [second, third] {
            fixture.undo.beginUndoGrouping()
            fixture.session.addStroke(stroke)
            fixture.undo.endUndoGrouping()
        }
        #expect(fixture.model.board.ink.map(\.id) == [first.id, second.id, third.id])
        // Uma passada do apagador que leva o do meio e o de cima é uma entrada só; desfazer devolve cada um no lugar.
        expectRoundTrip(fixture, named: "Apagar Traços") { fixture.session.removeStrokes([second.id, third.id]) }
        fixture.undo.undo()
        #expect(fixture.model.board.ink.map(\.id) == [first.id, second.id, third.id])
        fixture.undo.redo()
        expectRoundTrip(fixture, named: "Limpar Desenhos") { fixture.session.clearInk() }
        #expect(fixture.model.board.ink.isEmpty)
        #expect(!fixture.session.canClearInk, "sem tinta não há o que limpar")
    }

    @Test("Abrir uma pasta desliga a ferramenta e dentro dela não se desenha; marcar cartões e desenhar se excluem")
    func inkToolOnlyOnTheBoard() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        session.selectInkTool(.pen)
        #expect(session.ink.tool == .pen)

        session.setNavigation(path: [.collection(fixture.folder.id)], filter: nil)
        #expect(!session.ink.isActive, "abrir a pasta desliga a ferramenta")
        #expect(!session.canDraw)
        session.selectInkTool(.marker)
        #expect(!session.ink.isActive, "dentro da pasta a ferramenta não liga")
        let count = fixture.model.board.ink.count
        session.addStroke(Self.stroke(at: 0))
        #expect(fixture.model.board.ink.count == count, "nem grava traço")

        session.setNavigation(path: [], filter: nil)
        session.selectEraser()
        #expect(session.ink.isErasing)
        session.toggleMarkingMode()
        #expect(session.isMarkingMode && !session.ink.isActive, "marcar cartões desliga o apagador")
        session.selectInkTool(.pen)
        #expect(!session.isMarkingMode && session.ink.tool == .pen, "e escolher uma ferramenta desliga a marcação")
    }

    @Test("Num mural só para ver não se desenha: a ferramenta não liga e nada é gravado")
    func inkReadOnly() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.model.isReadOnly = true
        #expect(!fixture.session.canDraw)
        fixture.session.selectInkTool(.pen)
        #expect(!fixture.session.ink.isActive)
        fixture.session.addStroke(Self.stroke(at: 0))
        #expect(fixture.model.board.ink.isEmpty)
        #expect(!fixture.undo.canUndo)
    }

    @Test("Perder a permissão de desenhar com a ferramenta ligada a desliga")
    func losingPermissionDeactivatesTheTool() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        session.selectInkTool(.pen)
        #expect(session.ink.isActive)

        #if DEBUG
        // O mural passa a esperar o iCloud: só para ver.
        session.setAwaitingCloud(true)
        #expect(!session.canDraw)
        #expect(!session.ink.isActive, "a ferramenta sai junto com a permissão")
        session.setAwaitingCloud(false)
        #expect(session.canDraw)
        #endif

        // Qualquer outro caminho até o só para ver: a janela confere ao ver `canDraw` mudar.
        session.selectEraser()
        fixture.model.isReadOnly = true
        session.deactivateInkIfDrawingUnavailable()
        #expect(!session.ink.isActive)
    }

    // MARK: Formas nas alças

    /// Solta um retângulo nas alças, como o fim do arrasto faz, num grupo de desfazer (um evento da interface).
    private func dropRectangle(_ fixture: Fixture, at x: Double = 0) throws -> UUID {
        fixture.session.selectInkShape(.rectangle)
        fixture.undo.beginUndoGrouping()
        fixture.session.ink.beginPendingShape(
            InkShapes.Draft(.rectangle, from: BoardPoint(x: x, y: 40), to: BoardPoint(x: x + 160, y: 120)))
        fixture.undo.endUndoGrouping()
        return try #require(fixture.session.ink.pendingShape?.id)
    }

    @Test("A forma solta já está no desfazer como Desenhar, fora do mural; concluí-la grava sem outra entrada")
    func pendingShapeIsOneDrawEntry() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = fixture.model.board
        let id = try dropRectangle(fixture)
        #expect(fixture.model.board == before, "nas alças a forma não está no mural")
        #expect(fixture.undo.canUndo && fixture.undo.undoActionName == "Desenhar")

        // Concluir não registra nada: fora de um grupo, como no app, onde o grupo do evento só abre quando algo é registrado (um
        // grupo aberto à mão e fechado vazio ficaria na pilha como um passo que não desfaz nada).
        fixture.session.ink.commitPendingShape()
        #expect(fixture.model.board.ink.map(\.id) == [id])
        // Uma entrada só: desfazer volta ao mural de antes, refazer devolve a forma.
        fixture.undo.undo()
        #expect(fixture.model.board == before)
        #expect(!fixture.undo.canUndo)
        fixture.undo.redo()
        #expect(fixture.model.board.ink.map(\.id) == [id])
    }

    @Test("Desfazer com a forma nas alças a conclui e a tira; refazer a devolve como estava ajustada")
    func undoWhilePending() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = fixture.model.board
        let id = try dropRectangle(fixture)
        let ink = fixture.session.ink
        let draft = try #require(ink.pendingShape?.draft)
        ink.updatePendingShape(id, to: draft.moving(.end, to: BoardPoint(x: 400, y: 300), constrained: false))

        fixture.undo.undo()
        #expect(!ink.hasPendingShape, "desfazer conclui a forma")
        #expect(fixture.model.board == before, "e a tira do mural")
        #expect(fixture.undo.redoActionName == "Desenhar")
        fixture.undo.redo()
        let stroke = try #require(fixture.model.board.ink.first { $0.id == id })
        #expect(stroke.points.contains { abs($0.x - 400) < 0.01 && abs($0.y - 300) < 0.01 }, "refazer devolve a forma ajustada")
        #expect(ink.isActive, "a ferramenta continua ligada")
    }

    @Test("⌫ apaga a forma das alças e só a entrada dela no desfazer")
    func discardRemovesOnlyItsEntry() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let freehand = Self.stroke(at: 600)
        fixture.undo.beginUndoGrouping()
        fixture.session.addStroke(freehand)
        fixture.undo.endUndoGrouping()
        let before = fixture.model.board
        _ = try dropRectangle(fixture)
        let state = UndoState(undoManager: fixture.undo)

        fixture.session.ink.discardPendingShape()
        #expect(fixture.model.board == before, "nada é gravado")
        #expect(fixture.undo.canUndo && fixture.undo.undoActionName == "Desenhar", "fica a entrada do traço de antes")
        fixture.undo.undo()
        #expect(fixture.model.board.ink.isEmpty, "e desfazer tira o traço de antes, não a forma apagada")
        #expect(!fixture.undo.canUndo)
        #expect(!state.canUndo, "a barra acompanha")
    }

    @Test("Duas formas seguidas são duas entradas Desenhar, desfeitas na ordem")
    func twoShapesTwoEntries() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let first = try dropRectangle(fixture)
        // Escolher a forma de novo, como começar outro arrasto, conclui a primeira.
        let second = try dropRectangle(fixture, at: 400)
        #expect(fixture.model.board.ink.map(\.id) == [first])
        fixture.session.ink.commitPendingShape()
        #expect(fixture.model.board.ink.map(\.id) == [first, second])
        fixture.undo.undo()
        #expect(fixture.model.board.ink.map(\.id) == [first])
        fixture.undo.undo()
        #expect(fixture.model.board.ink.isEmpty)
    }

    @Test("Trocar de aba conclui a forma no mural da aba que sai")
    func tabSwitchCommits() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let id = try dropRectangle(fixture)
        fixture.session.suspendPresentation()
        #expect(fixture.model.board.ink.map(\.id) == [id])
        #expect(!fixture.session.ink.hasPendingShape)
    }

    @Test("Abrir uma pasta conclui a forma no mural de onde ela saiu e desliga a ferramenta; o desfazer a tira de lá")
    func openingAFolderCommitsOnTheBoard() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let id = try dropRectangle(fixture)
        fixture.session.setNavigation(path: [.collection(fixture.folder.id)], filter: nil)
        #expect(fixture.model.board.ink.map(\.id) == [id])
        #expect(!fixture.session.ink.isActive && !fixture.session.ink.hasPendingShape)
        fixture.undo.undo()
        #expect(fixture.model.board.ink.isEmpty)
    }

    @Test("Limpar Desenhos conclui a forma e a leva junto; desfazer devolve tudo")
    func clearingTakesThePendingShape() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let freehand = Self.stroke(at: 600)
        fixture.undo.beginUndoGrouping()
        fixture.session.addStroke(freehand)
        fixture.undo.endUndoGrouping()
        let id = try dropRectangle(fixture)
        #expect(fixture.session.canClearInk)
        fixture.undo.beginUndoGrouping()
        fixture.session.clearInk()
        fixture.undo.endUndoGrouping()
        #expect(fixture.model.board.ink.isEmpty)
        #expect(fixture.undo.undoActionName == "Limpar Desenhos")
        fixture.undo.undo()
        #expect(Set(fixture.model.board.ink.map(\.id)) == [freehand.id, id])
    }

    @Test("A gravação de saída (exportar, enviar o arquivo, sair do app) leva a forma das alças, e a ferramenta continua")
    func leavingFlushCommits() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let id = try dropRectangle(fixture)
        await fixture.session.flushAndPrepareToLeave()
        #expect(fixture.model.board.ink.map(\.id) == [id])
        #expect(!fixture.session.ink.hasPendingShape)
        #expect(fixture.session.ink.isActive)
    }

    @Test("Fechar a janela grava a forma das alças e não deixa entrada dela no desfazer")
    func closingCommitsWithoutOrphanEntry() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let id = try dropRectangle(fixture)
        let state = UndoState(undoManager: fixture.undo)
        await fixture.session.handleWindowWillClose()
        #expect(fixture.session.isClosed)
        #expect(!fixture.undo.canUndo, "a entrada da forma saiu com as outras")
        #expect(!state.canUndo)
        let reopened = try #require(try await BoardLibrary(rootDirectory: fixture.directory).open(fixture.route))
        #expect(reopened.board.ink.contains { $0.id == id }, "a forma foi gravada com o mural")
    }

    @Test("Num mural que ficou só para ver, a forma das alças some em silêncio e sem entrada no desfazer")
    func readOnlyDiscardsSilently() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = fixture.model.board
        _ = try dropRectangle(fixture)
        let error = fixture.model.lastError
        fixture.model.isReadOnly = true
        fixture.session.deactivateInkIfDrawingUnavailable()
        #expect(!fixture.session.ink.isActive && !fixture.session.ink.hasPendingShape)
        #expect(fixture.model.board == before)
        #expect(!fixture.undo.canUndo)
        #expect(fixture.model.lastError == error, "sem aviso")
    }

    // MARK: Curva continuada (Return)

    /// Solta uma curva reta nas alças, como o fim do arrasto faz, num grupo de desfazer (um evento da interface).
    private func dropCurve(_ fixture: Fixture) throws -> UUID {
        fixture.session.selectInkShape(.curve)
        fixture.undo.beginUndoGrouping()
        fixture.session.ink.beginPendingShape(
            InkShapes.Draft(.curve, from: BoardPoint(x: 40, y: 200), to: BoardPoint(x: 340, y: 200)))
        fixture.undo.endUndoGrouping()
        return try #require(fixture.session.ink.pendingShape?.id)
    }

    @Test("Return continua a curva sem entrada nova no desfazer; Esc a conclui num traço só, que ⌘Z tira inteiro")
    func returnContinuesTheCurve() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = fixture.model.board
        let id = try dropCurve(fixture)
        #expect(fixture.session.continueOrCommitPendingShape() == .continued, "Return continua a curva")
        #expect(fixture.session.continueOrCommitPendingShape() == .continued, "e continua de novo")
        let ink = fixture.session.ink
        #expect(ink.hasPendingShape && ink.pendingShape?.id == id)
        #expect(ink.pendingShape?.draft.pieceCount == 3)
        #expect(fixture.model.board == before, "nas alças a curva não está no mural")

        // Esc conclui (o `RootView` chama esta conclusão): um traço só, sem outra entrada no desfazer.
        ink.commitPendingShape()
        #expect(fixture.model.board.ink.map(\.id) == [id])
        fixture.undo.undo()
        #expect(fixture.model.board == before, "⌘Z tira a curva inteira")
        #expect(!fixture.undo.canUndo, "era uma entrada só")
        fixture.undo.redo()
        #expect(fixture.model.board.ink.map(\.id) == [id])
    }

    @Test("Return conclui o retângulo; ⌘Z com a curva continuada nas alças a tira inteira, e ⇧⌘Z a devolve inteira")
    func returnCommitsOtherShapesAndUndoTakesTheWholeCurve() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let rectangle = try dropRectangle(fixture)
        #expect(fixture.session.continueOrCommitPendingShape() == .committed, "o retângulo não continua")
        #expect(fixture.model.board.ink.map(\.id) == [rectangle], "Return o conclui")
        #expect(!fixture.session.ink.hasPendingShape)
        let withRectangle = fixture.model.board

        let curve = try dropCurve(fixture)
        #expect(fixture.session.continueOrCommitPendingShape() == .continued)
        let points = try #require(fixture.session.ink.pendingShape?.stroke?.points)
        fixture.undo.undo()
        #expect(!fixture.session.ink.hasPendingShape, "desfazer conclui a curva")
        #expect(fixture.model.board == withRectangle, "e a tira inteira")
        fixture.undo.redo()
        let stroke = try #require(fixture.model.board.ink.first { $0.id == curve })
        #expect(stroke.points.count == points.count, "refazer a devolve com os dois trechos")
        #expect(fixture.model.board.ink.map(\.id) == [rectangle, curve])
    }
}

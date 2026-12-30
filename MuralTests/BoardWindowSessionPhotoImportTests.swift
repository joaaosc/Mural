import AppKit
import Foundation
import MuralKit
import SwiftUI
import Testing
import UniformTypeIdentifiers
import VisionKit

@testable import Mural

/// A porta que segura os itens falsos do seletor: enquanto fechada, o item espera como o download de um original do iCloud Fotos.
@MainActor
final class PhotoImportGate {
    var arrivals = 0
    var isOpen = false
    /// As cópias entregues à sessão, para conferir que nenhuma sobra no disco.
    var delivered: [URL] = []
}

/// Item do seletor que entrega uma imagem local quando a porta abre e respeita o cancelamento como o `PhotosPickerItem`.
@MainActor
struct GatedPhotoSource: PhotoImportSource {
    let image: URL
    let gate: PhotoImportGate
    var supportedContentTypes: [UTType] { [.png] }

    func loadFileURL() async throws -> URL? {
        gate.arrivals += 1
        while !gate.isOpen { try await Task.sleep(for: .milliseconds(5)) }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: image, to: copy)
        gate.delivered.append(copy)
        return copy
    }
}

/// Porta de um download que ignora o cancelamento (o pior caso do iCloud Fotos): só termina quando alguém a abre.
@MainActor
final class StubbornGate {
    var arrivals = 0
    var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        for waiter in waiters { waiter.resume() }
        waiters = []
    }
}

@MainActor
struct StubbornPhotoSource: PhotoImportSource {
    let image: URL
    let gate: StubbornGate
    var supportedContentTypes: [UTType] { [.png] }

    func loadFileURL() async throws -> URL? {
        gate.arrivals += 1
        await withCheckedContinuation { gate.waiters.append($0) }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: image, to: copy)
        return copy
    }
}

@MainActor
@Suite("Importação de Fotos na sessão: uma por vez, andamento e cancelar")
struct BoardWindowSessionPhotoImportTests {
    private struct Fixture {
        let directory: URL
        let session: BoardWindowSession
        let model: BoardModel
        let undo: UndoManager
        let image: URL

        func photos(_ count: Int, gate: PhotoImportGate) -> [GatedPhotoSource] {
            Array(repeating: GatedPhotoSource(image: image, gate: gate), count: count)
        }
    }

    private func makeFixture() async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("photo-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Fotos")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let model = try #require(session.model)
        let undo = UndoManager()
        session.undoManager = undo
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let image = directory.appendingPathComponent("foto.png")
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: image)
        return Fixture(directory: directory, session: session, model: model, undo: undo, image: image)
    }

    @Test("uma segunda importação durante a primeira não a cancela nem perde o que ela trouxe")
    func secondImportKeepsTheFirst() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let first = PhotoImportGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(fixture.photos(2, gate: first))
        await waitUntil("a primeira importação começou a baixar") { first.arrivals == 1 }

        let second = PhotoImportGate()
        second.isOpen = true
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(fixture.photos(1, gate: second))
        first.isOpen = true

        await waitUntil("as duas fotos da primeira importação entraram") { fixture.model.board.items.count == 2 }
        #expect(fixture.model.board.items.count == 2)
        #expect(second.arrivals == 0)
        #expect(fixture.session.error != nil, "a segunda importação é recusada com um aviso, não em silêncio")
    }

    @Test("trocar de aba durante a importação não descarta o que ela trouxe")
    func tabSwitchKeepsTheImport() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let gate = PhotoImportGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(fixture.photos(2, gate: gate))
        await waitUntil("a importação começou a baixar") { gate.arrivals == 1 }

        fixture.session.invalidatePresentation()
        gate.isOpen = true

        await waitUntil("as duas fotos entraram no mural") { fixture.model.board.items.count == 2 }
        #expect(fixture.model.board.items.count == 2)
    }

    @Test("a faixa mostra o andamento, some no fim, e a importação inteira é uma entrada do desfazer")
    func progressAppearsAndClears() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let gate = PhotoImportGate()
        #expect(fixture.session.beginPhotoImport())
        fixture.session.startPhotoImport(fixture.photos(3, gate: gate))
        await waitUntil("a importação começou a baixar") { gate.arrivals == 1 }
        #expect(fixture.session.importProgress == "Importando 1 de 3 fotos…")

        // Com uma em curso, nem Fotos nem Arquivos abrem o painel.
        #expect(!fixture.session.beginPhotoImport())
        fixture.session.beginFileImport()
        #expect(!fixture.session.isImporterPresented)

        gate.isOpen = true
        await waitUntil("a faixa sumiu") { fixture.session.importProgress == nil }
        await waitUntil("as três fotos entraram no mural") { fixture.model.board.items.count == 3 }
        #expect(fixture.undo.undoActionName == "Importar Fotos")
        fixture.undo.undo()
        #expect(fixture.model.board.items.isEmpty)
        #expect(!fixture.undo.canUndo)
        // Terminada, a próxima importação abre de novo.
        #expect(fixture.session.beginPhotoImport())
    }

    @Test("cancelar não acrescenta nada, não deixa entrada de desfazer e apaga as cópias já recebidas")
    func cancelLeavesBoardCoherent() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let arrived = PhotoImportGate()
        arrived.isOpen = true
        let pending = PhotoImportGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(
            [GatedPhotoSource(image: fixture.image, gate: arrived), GatedPhotoSource(image: fixture.image, gate: pending)])
        await waitUntil("a segunda foto começou a baixar") { pending.arrivals == 1 }
        #expect(arrived.delivered.count == 1)

        fixture.session.cancelImport()
        #expect(fixture.session.importProgress == "Cancelando a importação…")
        // Enquanto o cancelamento termina, a recusa pede para esperar, não para cancelar de novo.
        #expect(!fixture.session.beginPhotoImport())
        #expect(fixture.session.error?.contains("sendo cancelada") == true)
        await waitUntil("a faixa sumiu") { fixture.session.importProgress == nil }

        #expect(fixture.model.board.items.isEmpty)
        #expect(!fixture.undo.canUndo)
        await waitUntil("a cópia recebida foi apagada") {
            arrived.delivered.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }
        }
        #expect(fixture.session.beginPhotoImport(), "depois de cancelar, a próxima importação abre")
    }

    @Test("a faixa de exportação aparece junto com a de importação")
    func exportBannerShowsAlongsideImport() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let gate = PhotoImportGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(fixture.photos(1, gate: gate))
        await waitUntil("a importação começou a baixar") { gate.arrivals == 1 }

        func height() -> CGFloat {
            NSHostingView(
                rootView: VStack(spacing: 8) { EditStatusBanner(session: fixture.session, model: fixture.model) }
            ).fittingSize.height
        }
        fixture.session.exportProgress = nil
        let importOnly = height()
        #expect(importOnly > 20, "a faixa de importação aparece sozinha: importOnly=\(importOnly)")
        fixture.session.exportProgress = "Preparando imagem…"
        let both = height()
        #expect(both > importOnly + 20, "importOnly=\(importOnly) both=\(both)")

        fixture.session.exportProgress = nil
        gate.isOpen = true
        await waitUntil("a faixa sumiu") { fixture.session.importProgress == nil }
    }

    @Test("o aviso falado de cancelada sai só quando a importação para")
    func cancelSpeaksOnlyWhenTheImportStops() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spoken = Spoken()
        fixture.session.postAnnouncement = { spoken.lines.append($0) }
        let gate = PhotoImportGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(fixture.photos(2, gate: gate))
        await waitUntil("a importação começou a baixar") { gate.arrivals == 1 }

        fixture.session.cancelImport()
        #expect(fixture.session.isCancellingImport)
        #expect(spoken.lines.contains("Cancelando a importação"))
        #expect(!spoken.lines.contains("Importação cancelada"))
        await waitUntil("a faixa sumiu") { fixture.session.importProgress == nil }
        await waitUntil("o aviso saiu") { spoken.lines.contains("Importação cancelada") }
        #expect(spoken.lines.filter { $0 == "Importação cancelada" }.count == 1)
        #expect(!fixture.session.isCancellingImport)
    }

    @Test("com a aba no fundo os avisos falados da importação ficam calados")
    func backgroundTabStaysQuiet() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spoken = Spoken()
        fixture.session.postAnnouncement = { spoken.lines.append($0) }
        let gate = PhotoImportGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(fixture.photos(1, gate: gate))
        await waitUntil("a importação começou a baixar") { gate.arrivals == 1 }

        fixture.session.suspendPresentation()
        gate.isOpen = true
        await waitUntil("a foto entrou no mural") { fixture.model.board.items.count == 1 }
        #expect(spoken.lines == ["Importando 1 foto"])
    }

    @Test("a aba que volta para a frente fala o fim da importação")
    func resumedTabSpeaksAgain() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spoken = Spoken()
        fixture.session.postAnnouncement = { spoken.lines.append($0) }
        let gate = PhotoImportGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(fixture.photos(1, gate: gate))
        await waitUntil("a importação começou a baixar") { gate.arrivals == 1 }

        fixture.session.suspendPresentation()
        fixture.session.resumePresentation()
        gate.isOpen = true
        await waitUntil("a foto entrou no mural") { fixture.model.board.items.count == 1 }
        await waitUntil("o aviso de conclusão saiu") { spoken.lines.contains("Importação concluída") }
        #expect(spoken.lines == ["Importando 1 foto", "Importação concluída"])
    }

    @Test("a importação de arquivos fala o andamento e é uma entrada do desfazer")
    func fileImportSpeaksAndIsOneUndoEntry() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spoken = Spoken()
        fixture.session.postAnnouncement = { spoken.lines.append($0) }
        fixture.session.beginFileImport()
        fixture.session.startFileImport([fixture.image])
        await waitUntil("o cartão entrou no mural") { fixture.model.board.items.count == 1 }
        await waitUntil("a faixa sumiu") { fixture.session.importProgress == nil }
        #expect(spoken.lines == ["Importando 1 arquivo…", "Importação concluída"])
        #expect(fixture.undo.undoActionName == "Importar Arquivos")
    }

    @Test("cancelar a importação de arquivos não deixa cartão, desfazer nem cópia no disco")
    func cancelledFileImportLeavesNothing() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spoken = Spoken()
        fixture.session.postAnnouncement = { spoken.lines.append($0) }
        let gate = PhotoImportGate()
        fixture.session.beforeFileImportCommit = {
            gate.arrivals += 1
            while !gate.isOpen { try? await Task.sleep(for: .milliseconds(5)) }
        }
        fixture.session.beginFileImport()
        fixture.session.startFileImport([fixture.image])
        await waitUntil("a cópia terminou e espera para entrar") { gate.arrivals == 1 }

        fixture.session.cancelImport()
        #expect(fixture.session.isCancellingImport)
        gate.isOpen = true
        await waitUntil("a faixa sumiu") { fixture.session.importProgress == nil }
        await waitUntil("o aviso saiu") { spoken.lines.last == "Importação cancelada" }

        #expect(fixture.model.board.items.isEmpty)
        #expect(!fixture.undo.canUndo)
        let files =
            FileManager.default.enumerator(at: fixture.directory, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.path.contains("/Items/") && !$0.hasDirectoryPath } ?? []
        #expect(files.isEmpty, "nenhuma cópia fica em Items/: \(files.map(\.lastPathComponent))")
    }

    @Test("fechar a janela conclui a edição e grava sem esperar o download do Fotos")
    func closingDoesNotWaitForThePhotoDownload() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let note = try #require(fixture.model.importText("nota", as: .text))
        fixture.session.beginEditing(note.id)
        var draft = NoteDraft(item: note)
        draft.text = "nota com texto novo"
        fixture.session.setNoteDraft(draft, for: note.id)
        let gate = StubbornGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport([StubbornPhotoSource(image: fixture.image, gate: gate)])
        await waitUntil("o download começou") { gate.arrivals == 1 }

        let closing = Task { await fixture.session.handleWindowWillClose() }
        await waitUntil("a edição concluiu com o download parado") {
            fixture.session.editingItemID == nil && !fixture.session.isDirty
        }
        gate.open()
        await closing.value

        #expect(fixture.model.board.items.count == 1, "só a nota; a foto cancelada não entra")
        #expect(fixture.model.board.item(id: note.id)?.text == "nota com texto novo")
    }

    @Test("colar arquivos mostra a faixa, cancela sem deixar cartão nem cópia e fala o cancelamento")
    func pastedFilesShowProgressAndCancel() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spoken = Spoken()
        fixture.session.postAnnouncement = { spoken.lines.append($0) }
        let gate = PhotoImportGate()
        fixture.session.beforePastedImportCommit = {
            gate.arrivals += 1
            while !gate.isOpen { try? await Task.sleep(for: .milliseconds(5)) }
        }
        let pasting = Task { await fixture.session.importPasted(.files([fixture.image]), into: nil, animation: nil) }
        await waitUntil("a cópia terminou e espera para entrar") { gate.arrivals == 1 }
        #expect(fixture.session.importProgress == "Importando 1 arquivo…")

        fixture.session.cancelImport()
        gate.isOpen = true
        #expect(await pasting.value == false)

        #expect(fixture.session.importProgress == nil)
        #expect(fixture.model.board.items.isEmpty)
        #expect(!fixture.undo.canUndo)
        #expect(spoken.lines.last == "Importação cancelada")
        let files =
            FileManager.default.enumerator(at: fixture.directory, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.path.contains("/Items/") && !$0.hasDirectoryPath } ?? []
        #expect(files.isEmpty, "nenhuma cópia fica em Items/: \(files.map(\.lastPathComponent))")
    }

    @Test("trocar de aba e voltar durante a cópia de um colar não descarta o que foi colado")
    func tabSwitchKeepsThePaste() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let gate = PhotoImportGate()
        fixture.session.beforePastedImportCommit = {
            gate.arrivals += 1
            while !gate.isOpen { try? await Task.sleep(for: .milliseconds(5)) }
        }
        let pasting = Task { await fixture.session.importPasted(.files([fixture.image]), into: nil, animation: nil) }
        await waitUntil("a cópia terminou e espera para entrar") { gate.arrivals == 1 }

        fixture.session.invalidatePresentation()
        gate.isOpen = true
        #expect(await pasting.value == true)

        #expect(fixture.model.board.items.count == 1)
    }

    @Test("a recusa síncrona que o soltar consulta diz que há importação em andamento e deixa o aviso")
    func dropAsksTheSessionSynchronously() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        #expect(!fixture.session.refusesImportWhileBusy())
        let gate = PhotoImportGate()
        fixture.session.beginPhotoImport()
        fixture.session.startPhotoImport(fixture.photos(1, gate: gate))
        await waitUntil("a importação começou a baixar") { gate.arrivals == 1 }

        #expect(fixture.session.refusesImportWhileBusy())
        #expect(fixture.session.error?.contains("já está em andamento") == true)
        #expect(fixture.session.droppedFilesAccepted([fixture.image]).isEmpty, "ocupada, os arquivos do soltar são recusados")
        gate.isOpen = true
        await waitUntil("a faixa sumiu") { fixture.session.importProgress == nil }
        #expect(!fixture.session.refusesImportWhileBusy())
        #expect(fixture.session.droppedFilesAccepted([fixture.image]) == [fixture.image])
    }

    @Test("um segundo colar durante a importação é recusado com aviso, e colar de novo depois funciona")
    func secondPasteIsRefusedWithANotice() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spoken = Spoken()
        fixture.session.postAnnouncement = { spoken.lines.append($0) }
        let gate = PhotoImportGate()
        fixture.session.beforePastedImportCommit = {
            gate.arrivals += 1
            // Só a primeira espera: sem a recusa a segunda também passaria aqui, e o teste falharia em vez de travar.
            guard gate.arrivals == 1 else { return }
            while !gate.isOpen { try? await Task.sleep(for: .milliseconds(5)) }
        }
        let first = Task { await fixture.session.importPasted(.files([fixture.image]), into: nil, animation: nil) }
        await waitUntil("a primeira cópia espera para entrar") { gate.arrivals == 1 }

        await fixture.session.importPasted(.files([fixture.image]), into: nil, animation: nil)
        #expect(fixture.session.error?.contains("já está em andamento") == true)
        #expect(spoken.lines.contains { $0.contains("já está em andamento") })
        #expect(gate.arrivals == 1, "o segundo colar não chegou a copiar")

        gate.isOpen = true
        #expect(await first.value == true)
        #expect(fixture.model.board.items.count == 1)
        await fixture.session.importPasted(.files([fixture.image]), into: nil, animation: nil)
        #expect(fixture.model.board.items.count == 2, "depois de terminar, colar de novo importa")
    }
}

/// Guarda os avisos falados que a sessão teria enviado ao sistema.
@MainActor
final class Spoken {
    var lines: [String] = []
}

extension BoardWindowSessionPhotoImportTests {
    @Test("O recorte é uma cópia PNG independente e pode ser desfeito e refeito", arguments: [false, true])
    func imageSubject(inFolder: Bool) async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let model = fixture.model
        let session = fixture.session
        let parent = inFolder ? model.createFolder(named: "Fotos").id : nil
        let data = try Data(contentsOf: fixture.image)
        let source = try #require(model.importData(data, fileExtension: "png", kind: .image, title: "Original", into: parent))
        let originalURL = try #require(model.fileURL(for: source))
        let image = try #require(NSBitmapImageRep(data: data)?.cgImage)
        session.path = [.item(source.id)]
        let changes = NSPasteboard.general.changeCount
        let created = try await session.createImageSubject(
            image, source: source, presentation: session.readingPresentationToken(for: source.id), undoManager: fixture.undo)
        #expect(created)
        #expect(NSPasteboard.general.changeCount == changes)
        #expect(session.path.last == .item(source.id))
        #expect(model.item(id: source.id) == source)
        #expect(try Data(contentsOf: originalURL) == data)
        let copy = try #require(model.board.items.first { $0.kind == .image && $0.id != source.id })
        let url = try #require(model.fileURL(for: copy))
        #expect(url != originalURL && url.pathExtension == "png")
        #expect(copy.parentID == parent && copy.caption == nil && copy.tags.isEmpty)
        let bitmap = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
        #expect(bitmap.hasAlpha)
        #expect(bitmap.colorAt(x: 0, y: 0)?.alphaComponent == 0)
        fixture.undo.undo()
        #expect(model.item(id: copy.id) == nil)
        #expect(FileManager.default.fileExists(atPath: url.path))
        fixture.undo.redo()
        #expect(model.item(id: copy.id) == copy)
    }

    @Test("Perder a origem ou a autorização descarta o PNG preparado", arguments: ["permissão", "pasta", "aba", "sessão", "cancelar"])
    func staleSubject(reason: String) async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let model = fixture.model
        let session = fixture.session
        let parent = model.createFolder(named: "Fotos")
        let data = try Data(contentsOf: fixture.image)
        let source = try #require(model.importData(data, fileExtension: "png", kind: .image, title: "Original", into: parent.id))
        let directory = try #require(model.fileURL(for: source)).deletingLastPathComponent()
        let image = try #require(NSBitmapImageRep(data: data)?.cgImage)
        session.path = [.item(source.id)]
        let token = session.readingPresentationToken(for: source.id)
        session.beforePastedImportCommit = {
            switch reason {
            case "permissão": model.isReadOnly = true
            case "pasta": model.delete(parent.id)
            case "aba": session.suspendPresentation()
            case "cancelar": session.cancelImport()
            default: session.invalidatePresentation()
            }
        }
        defer { session.beforePastedImportCommit = nil }
        do {
            let created = try await session.createImageSubject(image, source: source, presentation: token, undoManager: fixture.undo)
            #expect(!created)
        } catch is CancellationError {
            #expect(reason == "cancelar")
        }
        #expect(!fixture.undo.canUndo)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.filter { $0 != source.fileName }.isEmpty)
    }

    @Test("Sem desfazer ou com outra importação em curso o recorte não inicia")
    func busySubject() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let data = try Data(contentsOf: fixture.image)
        let source = try #require(fixture.model.importData(data, fileExtension: "png", kind: .image, title: "Original"))
        let image = try #require(NSBitmapImageRep(data: data)?.cgImage)
        session.path = [.item(source.id)]
        let token = session.readingPresentationToken(for: source.id)
        let missing = try await session.createImageSubject(image, source: source, presentation: token, undoManager: nil)
        #expect(!missing)
        let gate = PhotoImportGate()
        session.beginPhotoImport()
        session.startPhotoImport(fixture.photos(1, gate: gate))
        let busy = try await session.createImageSubject(image, source: source, presentation: token, undoManager: fixture.undo)
        #expect(!busy)
        gate.isOpen = true
        await waitUntil("a importação inicial terminou") { fixture.model.board.items.count == 2 }
    }

    @Test("Sair da imagem antes de o recorte começar devolve o botão", .enabled { await ImageDetailAnalysis.isSupported })
    func subjectInterruptedBeforeStarting() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let data = try Data(contentsOf: fixture.image)
        let source = try #require(fixture.model.importData(data, fileExtension: "png", kind: .image, title: "Original"))
        session.path = [.item(source.id)]
        let analysis = ImageDetailAnalysis()
        let overlay = ImageAnalysisOverlayView()
        analysis.activate(url: fixture.image, session: session, item: source, token: session.readingPresentationToken(for: source.id))
        analysis.overlay = overlay
        analysis.createCard()
        #expect(analysis.isCreating)
        session.path = []
        await waitUntil("o recorte interrompido soltar o botão") { !analysis.isCreating }
    }
}

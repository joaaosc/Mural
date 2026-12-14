import AppKit
import Foundation
import MuralKit
import Testing

@testable import MuralEditorKit

/// O rascunho que o Editor do Buvard guarda sozinho: ida e volta, um pedido só para vários seguidos, vazio apaga, arquivo estragado.
@MainActor
@Suite("Rascunho automático do editor")
struct EditorAutosaveTests {
    /// Uma pasta de teste com espaço no caminho, como `Application Support`.
    private func place() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "Rascunho automático \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Uma instância sobre a pasta; outra instância sobre a mesma pasta faz o papel do app aberto de novo.
    private func makeAutosave(in place: URL, delay: Duration = .milliseconds(80)) -> EditorAutosave {
        EditorAutosave(root: place.appending(path: EditorAutosave.folderName, directoryHint: .isDirectory), delay: delay)
    }

    private func png() -> Data {
        let image = NSImage(size: NSSize(width: 16, height: 8), flipped: false) { rect in
            NSColor.blue.setFill()
            rect.fill()
            return true
        }
        return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    }

    private func tiff() -> Data {
        NSImage(size: NSSize(width: 4, height: 4)).tiffRepresentation ?? Data([1, 2, 3])
    }

    /// Texto, um cartão embutido e duas imagens (uma que o anexo guarda como está, outra que o Buvard converte).
    private func richDocument() -> TextEditorDocument {
        let document = TextEditorDocument()
        document.text = "Visita à obra.\n\n"
        document.insertCards([.contact(ContactSnapshot(givenName: "Fulana", familyName: "de Tal"))])
        document.insertImages([.data(png(), fileExtension: "png"), .needsPNGConversion(tiff())])
        document.insertText("\n\nFim.\n\n\n")
        return document
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    private func entries(of url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)).sorted()
    }

    @Test("Ida e volta: texto, cartão e imagens voltam iguais numa instância nova, e as imagens ficam em Restored")
    func roundTrip() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let document = richDocument()
        await makeAutosave(in: place).saveNow(document)

        let reopened = makeAutosave(in: place)
        let contents = try #require(await reopened.restore())
        #expect(contents.text == document.deliverableText)
        #expect(contents.embeds == document.embeds)
        #expect(contents.images.count == 2)
        var kept = 0
        var converted = 0
        for source in contents.images.values {
            switch source {
            case .file(let url):
                kept += 1
                #expect(url.deletingLastPathComponent().lastPathComponent == "Restored", "\(url)")
                #expect(try Data(contentsOf: url) == png())
            case .needsPNGConversion(let data):
                converted += 1
                #expect(data == tiff())
            case .data:
                Issue.record("as imagens voltam como arquivo ou para converter")
            }
        }
        #expect(kept == 1 && converted == 1)

        // O mesmo caminho, entregue direto ao documento do editor.
        let target = TextEditorDocument()
        await makeAutosave(in: place).restore(into: target)
        #expect(target.text == document.deliverableText)
        #expect(target.embeds == document.embeds)
        #expect(target.images.count == 2 && target.hasImages && target.hasEmbeds)
    }

    @Test("As imagens que voltaram sobrevivem à gravação seguinte, que troca a pasta do rascunho")
    func restoredImagesSurviveNextSave() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        await makeAutosave(in: place).saveNow(richDocument())

        let second = makeAutosave(in: place)
        let document = TextEditorDocument()
        await second.restore(into: document)
        document.insertText("\n\nMais uma linha.")
        await second.saveNow(document)

        let again = try #require(await makeAutosave(in: place).restore())
        #expect(again.text.hasSuffix("Mais uma linha."))
        #expect(again.images.count == 2, "as imagens apontavam para a pasta trocada e se perderiam")
        for source in again.images.values {
            if case .file(let url) = source { #expect(try Data(contentsOf: url) == png()) }
        }
    }

    @Test("Pedidos seguidos viram uma gravação só, com o texto mais novo, e só depois da pausa")
    func consecutiveRequestsWriteOnce() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place, delay: .milliseconds(120))
        let document = TextEditorDocument()
        for text in ["um", "um dois", "um dois três"] {
            document.text = text
            autosave.scheduleSave(document)
        }
        #expect(!exists(autosave.store.draftFolder), "nada é gravado antes da pausa")
        await autosave.waitUntilSettled()
        #expect(autosave.writeCount == 1)
        #expect(try #require(await makeAutosave(in: place).restore()).text == "um dois três")

        document.text = "um dois três quatro"
        autosave.scheduleSave(document)
        await autosave.waitUntilSettled()
        #expect(autosave.writeCount == 2, "um pedido depois da pausa é outra gravação")
        #expect(try #require(await makeAutosave(in: place).restore()).text == "um dois três quatro")
    }

    @Test("Gravar agora vale mais que a espera pendente: grava uma vez só, com o texto de agora")
    func saveNowReplacesPendingWait() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place, delay: .seconds(30))
        let document = TextEditorDocument()
        document.text = "antes"
        autosave.scheduleSave(document)
        document.text = "agora"
        await autosave.saveNow(document)
        #expect(autosave.writeCount == 1)
        #expect(try #require(await makeAutosave(in: place).restore()).text == "agora")
    }

    @Test("Digitação durante a restauração é salva antes da saída, mesmo se o texto for apagado", arguments: [false, true])
    func editsDuringRestoreAreSavedBeforeExit(clearsText: Bool) async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let original = TextEditorDocument()
        original.text = "Rascunho anterior"
        await makeAutosave(in: place).saveNow(original)

        let autosave = makeAutosave(in: place, delay: .milliseconds(80))
        let document = TextEditorDocument()
        let restoration = Task.immediate { await autosave.restore(into: document) }
        try #require(autosave.isRestoring)

        document.text = "Texto novo"
        autosave.scheduleSave(document)
        if clearsText {
            document.clear()
            autosave.scheduleSave(document)
        }
        await autosave.saveNow(document)
        let wasRestoringAfterSave = autosave.isRestoring
        let writesAfterSave = autosave.writeCount
        await autosave.waitUntilSettled()
        let settledWrites = autosave.writeCount
        _ = await restoration.value

        #expect(!wasRestoringAfterSave, "saveNow espera o término da restauração")
        #expect(writesAfterSave == 1, "a edição, mesmo vazia, substitui o rascunho anterior")
        #expect(settledWrites == 1, "não há uma gravação atrasada depois da saída")
        let saved = await makeAutosave(in: place).restore()
        if clearsText {
            #expect(saved == nil)
        } else {
            #expect(try #require(saved).text == "Texto novo")
        }
    }

    @Test("Sair logo depois de abrir, com o documento intocado, preserva o rascunho e devolve o texto ao documento")
    func saveNowDuringRestoreKeepsDraft() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let original = TextEditorDocument()
        original.text = "Rascunho anterior"
        await makeAutosave(in: place).saveNow(original)

        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        let restoration = Task.immediate { await autosave.restore(into: document) }
        try #require(autosave.isRestoring)

        await autosave.saveNow(document)
        _ = await restoration.value

        #expect(document.text == "Rascunho anterior", "o texto guardado volta ao documento intocado")
        #expect(exists(autosave.store.draftFolder), "a saída não apaga o rascunho")
        #expect(await makeAutosave(in: place).restore()?.text == "Rascunho anterior")
        // Uma segunda saída, já com o texto de volta, continua gravando o mesmo texto.
        await autosave.saveNow(document)
        #expect(await makeAutosave(in: place).restore()?.text == "Rascunho anterior")
    }

    @Test("Documento vazio, ou só com espaços, apaga o rascunho")
    func emptyDocumentDeletesDraft() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        document.text = "Comprar pão"
        await autosave.saveNow(document)
        #expect(exists(autosave.store.draftFolder))

        document.clear()
        autosave.scheduleSave(document)
        await autosave.waitUntilSettled()
        #expect(!exists(autosave.store.draftFolder), "esvaziar o texto apaga o rascunho")
        #expect(await makeAutosave(in: place).restore() == nil)

        document.text = "Outra vez"
        await autosave.saveNow(document)
        document.text = " \n\n "
        await autosave.saveNow(document)
        #expect(!exists(autosave.store.draftFolder), "só espaços também é vazio")
        await autosave.saveNow(document)
        #expect(!exists(autosave.store.draftFolder), "apagar o que já não existe não é erro")
    }

    @Test("Um draft.json estragado devolve nil sem travar, guarda a pasta ruim de lado e a gravação seguinte conserta")
    func corruptedDraftYieldsNil() async throws {
        for corruption in ["isto não é JSON", "", "sem arquivo"] {
            let place = try place()
            defer { try? FileManager.default.removeItem(at: place) }
            let document = TextEditorDocument()
            document.text = "Texto bom"
            await makeAutosave(in: place).saveNow(document)
            let folder = makeAutosave(in: place).store.draftFolder
            let file = folder.appending(path: TextEditorDraft.fileName)
            if corruption == "sem arquivo" {
                try FileManager.default.removeItem(at: file)
            } else {
                try Data(corruption.utf8).write(to: file)
            }

            #expect(await makeAutosave(in: place).restore() == nil, "\(corruption)")
            #expect(exists(folder.deletingLastPathComponent().appending(path: "Unreadable")), "a pasta ruim não é apagada")

            await makeAutosave(in: place).saveNow(document)
            #expect(try #require(await makeAutosave(in: place).restore()).text == "Texto bom")
        }
    }

    @Test("A gravação troca a pasta inteira: nem imagens velhas nem pastas de gravação ficam para trás")
    func writeReplacesWholeFolder() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        await autosave.saveNow(richDocument())
        #expect(try entries(of: autosave.store.draftFolder).count == 3, "draft.json e as duas imagens")

        let document = TextEditorDocument()
        document.text = "Só texto agora"
        await autosave.saveNow(document)
        #expect(try entries(of: autosave.store.draftFolder) == [TextEditorDraft.fileName], "as imagens velhas saíram")
        #expect(try entries(of: autosave.store.root) == ["Draft"], "sem pastas Writing-* sobrando")
    }

    @Test("Falha na troca da pasta preserva o rascunho já gravado")
    func failedInstallKeepsPreviousDraft() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        await autosave.saveNow(richDocument())
        let files = try entries(of: autosave.store.draftFolder)
        let missing = autosave.store.root.appending(path: "Writing-ausente", directoryHint: .isDirectory)

        #expect(throws: POSIXError.self) { try autosave.store.install(missing) }

        #expect(try entries(of: autosave.store.draftFolder) == files)
        let restored = try #require(await makeAutosave(in: place).restore())
        #expect(restored.text.contains("Visita à obra."))
        #expect(restored.images.count == 2)
    }

    @Test("Gravação que falha deixa o rascunho anterior como estava e não deixa pasta pela metade")
    func failedWriteKeepsPreviousDraft() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        document.text = "Versão boa"
        await autosave.saveNow(document)

        // A imagem já está na pasta nova quando o JSON falha: uma duração NaN não tem como ir para `draft.json`.
        let broken = TextEditorDocument()
        broken.insertImages([.data(png(), fileExtension: "png")])
        broken.insertCards([.music(MusicSnapshot(kind: .song, title: "Faixa", duration: .nan))])
        #expect(await autosave.saveNow(broken) == .notSaved)

        #expect(try entries(of: autosave.store.root) == ["Draft"], "a pasta da gravação que falhou foi apagada")
        #expect(try #require(await makeAutosave(in: place).restore()).text == "Versão boa")
    }

    @Test("O resultado da gravação conta as imagens que ficaram de fora e volta a \"guardado\" sem elas")
    func saveResultCountsImagesLeftOut() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        let tokens = (0...TextEditorDraft.maximumImageCount).map { _ in UUID() }
        for token in tokens { document.images[token] = .data(png(), fileExtension: "png") }
        document.text = tokens.map(NoteImageMarkup.pendingLine(token:)).joined(separator: "\n\n")
        #expect(await autosave.saveNow(document) == .imagesLeftOut(1))
        #expect(autosave.lastSave == .imagesLeftOut(1))

        document.text = "Só texto"
        await autosave.saveNow(document)
        #expect(autosave.lastSave == .saved)
    }

    @Test("Esvaziar sem conseguir apagar o rascunho guardado não diz que guardou")
    func emptyingWithAStuckDraftReportsNotSaved() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        #expect(await autosave.saveNow(richDocument()) == .saved)

        // Pasta-mãe sem escrita: o rascunho antigo não pode ser apagado.
        let root = autosave.store.root.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root) }
        #expect(await autosave.saveNow(TextEditorDocument()) == .notSaved)
        #expect(autosave.lastSave == .notSaved)
        let draft = try await TextEditorDraft.load(from: autosave.store.draftFolder)
        #expect(draft.text.contains("Visita à obra."))
        #expect(draft.images.count == 2)
    }

    @Test("O resultado da gravação diz quando nada foi guardado, por erro")
    func saveResultReportsWritesThatFail() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        document.text = "Versão boa"
        await autosave.saveNow(document)
        #expect(autosave.lastSave == .saved)

        let broken = TextEditorDocument()
        broken.insertCards([.music(MusicSnapshot(kind: .song, title: "Faixa", duration: .nan))])
        let failed = Task.immediate { await autosave.saveNow(broken) }
        document.text = "Versão seguinte"
        let recovered = Task.immediate { await autosave.saveNow(document) }
        #expect(await failed.value == .notSaved)
        #expect(await recovered.value == .saved)
        #expect(autosave.lastSave == .saved)
        #expect(await makeAutosave(in: place).restore()?.text == "Versão seguinte")
    }

    @Test("Mais de 50 imagens não param a gravação: o texto escrito depois volta, a imagem já guardada fica e a nova sai com a linha")
    func tooManyImagesStillSaveText() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        document.text = "Antes\n\n"
        document.insertImages([.data(png(), fileExtension: "png")])
        document.insertText("\n\nDepois")
        await autosave.saveNow(document)
        let saved = try #require(document.images.keys.first)

        // 50 imagens novas ANTES da guardada: na ordem do texto, ela seria a 51ª.
        let fresh = (0..<TextEditorDraft.maximumImageCount).map { _ in UUID() }
        for token in fresh { document.images[token] = .data(png(), fileExtension: "png") }
        let lines = fresh.map(NoteImageMarkup.pendingLine(token:)).joined(separator: "\n\n")
        document.text = lines + "\n\n" + document.text + "\n\nEscrito depois do limite"
        await autosave.saveNow(document)

        let contents = try #require(await makeAutosave(in: place).restore())
        #expect(contents.text.contains("Antes") && contents.text.hasSuffix("Escrito depois do limite"), "\(contents.text.suffix(80))")
        #expect(contents.images.count == TextEditorDraft.maximumImageCount)
        #expect(contents.images[saved] != nil, "a imagem que já estava guardada não sai para dar lugar a uma nova")
        #expect(!contents.text.contains(try #require(fresh.last).uuidString), "a linha da imagem que ficou de fora sai com ela")
        #expect(contents.text.split(separator: "\n").filter { NoteImageMarkup.isPendingLine($0) }.count == contents.images.count)
    }

    @Test("A abertura apaga as sobras de uma gravação interrompida e das imagens da abertura anterior, e deixa o resto")
    func openingRemovesLeftovers() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let document = TextEditorDocument()
        document.text = "Guardado"
        let autosave = makeAutosave(in: place)
        await autosave.saveNow(document)

        let root = autosave.store.root
        let interrupted = root.appending(path: "Writing-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: interrupted, withIntermediateDirectories: true)
        try Data([1]).write(to: interrupted.appending(path: "pela-metade.png"))
        try FileManager.default.createDirectory(at: autosave.store.restoredFolder, withIntermediateDirectories: true)
        try Data([1]).write(to: autosave.store.restoredFolder.appending(path: "velha.png"))
        try Data([1]).write(to: root.appending(path: "alheio.txt"))

        let contents = try #require(await makeAutosave(in: place).restore())
        #expect(contents.text == "Guardado")
        #expect(try entries(of: root) == ["Draft", "alheio.txt"])
    }

    @Test("O texto que a pessoa já escreveu enquanto o arquivo era lido vale mais que o guardado")
    func typedTextWinsOverRestoredOne() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let saved = TextEditorDocument()
        saved.text = "Guardado"
        await makeAutosave(in: place).saveNow(saved)

        let typed = TextEditorDocument()
        typed.text = "Digitado agora"
        let contents = await makeAutosave(in: place).restore(into: typed)
        #expect(typed.text == "Digitado agora")
        #expect(contents?.text == "Guardado", "o rascunho em disco continua lido, só não é aplicado")
    }

    @Test("Depois de restaurar, as gravações voltam a valer")
    func savesWorkAfterRestore() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        await autosave.restore(into: document)
        #expect(document.isEmpty, "sem rascunho, o documento fica como estava")
        document.text = "Primeira linha"
        autosave.scheduleSave(document)
        await autosave.waitUntilSettled()
        #expect(try #require(await makeAutosave(in: place).restore()).text == "Primeira linha")
    }

    @Test("Imagem colada de um arquivo que sumiu não derruba a gravação: o texto novo é guardado e a cópia anterior da imagem fica")
    func vanishedPastedFileStillSavesText() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let original = place.appending(path: "foto.png")
        try png().write(to: original)
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        document.text = "Antes\n\n"
        document.insertImages([.file(original)])
        await autosave.saveNow(document)

        try FileManager.default.removeItem(at: original)
        document.insertText("\n\nDigitado depois")
        await autosave.saveNow(document)

        let contents = try #require(await makeAutosave(in: place).restore())
        #expect(contents.text.hasSuffix("Digitado depois"))
        #expect(contents.images.count == 1, "a cópia que o rascunho anterior já tinha foi reaproveitada")
    }

    @Test("Arquivo de imagem do rascunho ilegível: o texto volta e a pasta ruim fica de lado, mesmo com um documento vazio gravado")
    func unreadableImageKeepsTextAndFolder() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        await autosave.saveNow(richDocument())
        let images = try entries(of: autosave.store.draftFolder).filter { $0 != TextEditorDraft.fileName }
        try FileManager.default.removeItem(at: autosave.store.draftFolder.appending(path: try #require(images.first)))

        let reopened = makeAutosave(in: place)
        let target = TextEditorDocument()
        await reopened.restore(into: target)
        #expect(target.text.contains("Visita à obra."), "o texto do rascunho não se perde")
        #expect(!target.embeds.isEmpty)

        await reopened.saveNow(TextEditorDocument())
        #expect(try entries(of: autosave.store.root).contains("Unreadable"), "o rascunho ilegível não é apagado")
    }

    @Test("Imagem de arquivo que sumiu sem cópia anterior: a linha do marcador sai do texto gravado")
    func vanishedFileWithoutCopyLeavesNoOrphanLine() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let original = place.appending(path: "foto.png")
        try png().write(to: original)
        let document = TextEditorDocument()
        document.text = "Antes\n\n"
        document.insertImages([.file(original)])
        document.insertText("\n\nDepois")
        try FileManager.default.removeItem(at: original)
        await makeAutosave(in: place).saveNow(document)

        let contents = try #require(await makeAutosave(in: place).restore())
        #expect(!contents.text.contains("mural-colando:"), "\(contents.text)")
        #expect(contents.text.contains("Antes") && contents.text.contains("Depois"))
    }

    @Test("Erro ao copiar imagem já guardada recusa o novo rascunho e deixa o anterior íntegro")
    func failedReuseKeepsPreviousImage() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let original = place.appending(path: "foto.png")
        let image = png()
        try image.write(to: original)
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        document.insertImages([.file(original)])
        #expect(await autosave.saveNow(document) == .saved)
        try FileManager.default.removeItem(at: original)

        let folder = autosave.store.draftFolder
        let previous = try TextEditorDraft.read(from: folder)
        let name = try #require(previous.images.values.first?.fileName)
        let writing = place.appending(path: "Writing-ocupado", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: writing.appending(path: name), withIntermediateDirectories: true)
        document.insertText("\n\nTexto novo")

        #expect(throws: (any Error).self) {
            try TextEditorDraft.write(.init(document), to: writing, skippingUnreadableImages: true, reusingFrom: folder)
        }
        #expect(!exists(writing.appending(path: TextEditorDraft.fileName)))
        #expect(try Data(contentsOf: folder.appending(path: name)) == image)
    }

    @Test("Um anexo vazio não torna ilegível o rascunho recém-gravado")
    func emptyImageDoesNotCorruptDraft() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        let document = TextEditorDocument()
        document.text = "Antes\n\n"
        document.insertImages([.data(Data(), fileExtension: "png")])
        document.insertText("\n\nDepois")

        #expect(await autosave.saveNow(document) == .imagesLeftOut(1))
        let draft = try await TextEditorDraft.load(from: autosave.store.draftFolder)
        #expect(draft.images.isEmpty)
        #expect(draft.text.contains("Antes") && draft.text.contains("Depois"))
        #expect(!draft.text.contains("mural-colando:"))
    }

    @Test("Texto e imagens recuperados de rascunho ilegível são gravados mesmo sem editar")
    func recoveryKeepsReadableImages() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        await autosave.saveNow(richDocument())
        let names = try entries(of: autosave.store.draftFolder).filter { $0 != TextEditorDraft.fileName }
        try FileManager.default.removeItem(at: autosave.store.draftFolder.appending(path: try #require(names.first)))

        let reopened = makeAutosave(in: place)
        let document = TextEditorDocument()
        let contents = try #require(await reopened.restore(into: document))
        #expect(contents.images.count == 1, "a imagem boa volta")
        #expect(contents.text.components(separatedBy: "mural-colando:").count - 1 == 1, "só a linha da imagem que voltou")
        #expect(!exists(autosave.store.draftFolder), "a pasta ilegível foi movida para quarentena")

        #expect(await reopened.saveNow(document) == .saved)

        let restored = try #require(await makeAutosave(in: place).restore())
        #expect(restored.text == contents.text)
        #expect(Set(restored.images.keys) == Set(contents.images.keys))
    }

    @Test("Versões futuras ficam guardadas com os anexos e não impedem um novo rascunho")
    func futureDraftsAreKeptIndividually() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let autosave = makeAutosave(in: place)
        let root = autosave.store.root
        let legacyAside = root.appending(path: "Unreadable-novo", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: legacyAside, withIntermediateDirectories: true)
        let attachment = "anexo.bin"
        let legacyData = Data([1])
        try legacyData.write(to: legacyAside.appending(path: attachment))
        var expected: [Data: Data] = [:]
        for offset in 1...2 {
            var draft = TextEditorDraft(text: "Versão futura \(offset)")
            draft.version += offset
            let data = try JSONEncoder().encode(draft)
            let bytes = Data([UInt8(offset + 1)])
            expected[data] = bytes
            let folder = autosave.store.draftFolder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appending(path: TextEditorDraft.fileName))
            try bytes.write(to: folder.appending(path: attachment))
            #expect(await autosave.restore() == nil)
            #expect(!exists(folder))
        }

        let backups = try entries(of: root).filter { $0 != legacyAside.lastPathComponent }
        #expect(backups.count == expected.count)
        for name in backups {
            let url = root.appending(path: name, directoryHint: .isDirectory)
            let json = try Data(contentsOf: url.appending(path: TextEditorDraft.fileName))
            #expect(try Data(contentsOf: url.appending(path: attachment)) == expected.removeValue(forKey: json))
        }
        #expect(expected.isEmpty)
        #expect(try Data(contentsOf: legacyAside.appending(path: attachment)) == legacyData)

        let document = TextEditorDocument()
        document.text = "Novo rascunho"
        await autosave.saveNow(document)
        #expect(await makeAutosave(in: place).restore()?.text == "Novo rascunho")
    }

    @Test("Restauração intocada não regrava o rascunho no primeiro onChange nem em saveNow")
    func untouchedRestoreSkipsRedundantRewrite() async throws {
        let place = try place()
        defer { try? FileManager.default.removeItem(at: place) }
        let original = TextEditorDocument()
        original.text = "Texto já salvo"
        await makeAutosave(in: place).saveNow(original)

        let reopened = makeAutosave(in: place, delay: .milliseconds(30))
        let document = TextEditorDocument()
        await reopened.restore(into: document)
        #expect(document.text == "Texto já salvo")

        // O primeiro scheduleSave vindo do onChange da restauração e o saveNow da saída não regravam nada.
        reopened.scheduleSave(document)
        await reopened.waitUntilSettled()
        #expect(reopened.writeCount == 0)
        let result = await reopened.saveNow(document)
        #expect(result == .saved)
        #expect(reopened.writeCount == 0)

        // Qualquer edição real volta a gravar normalmente.
        document.text = "Texto editado"
        let saved = await reopened.saveNow(document)
        #expect(saved == .saved)
        #expect(reopened.writeCount == 1)
    }
}

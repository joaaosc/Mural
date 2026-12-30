import Foundation
import MuralKit
import Testing

@testable import MuralEditorKit

/// O envio do Editor do Buvard: o endereço aberto, o recibo do colar, a limpeza da caixa de saída e as falhas.
@MainActor
@Suite("Envio do editor ao Buvard")
struct EditorDraftSenderTests {
    private final class Recorder {
        var urls: [URL] = []
    }

    private struct Unavailable: Error {}

    private func outbox() throws -> EditorOutbox {
        let root = FileManager.default.temporaryDirectory.appending(path: "Envio-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return EditorOutbox(root: root)
    }

    private func document(_ text: String) -> TextEditorDocument {
        let document = TextEditorDocument()
        document.text = text
        return document
    }

    @Test("Com o recibo do Buvard, o auxiliar diz onde o texto foi colado e a caixa de saída fica limpa")
    func receiptCleansTheOutbox() async throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        let recorder = Recorder()
        let sender = EditorDraftSender(outbox: box, pollInterval: .milliseconds(10)) { url in
            recorder.urls.append(url)
            // O Buvard lê o rascunho, cola e grava o recibo.
            guard let id = EditorOutbox.draftID(from: url) else { throw Unavailable() }
            _ = try TextEditorDraft.read(from: box.folder(for: id))
            try box.markDone(id, boardName: "Casa")
        }
        sender.send(document("Comprar pão"))
        #expect(sender.status == .waiting)
        await sender.waitUntilSettled()
        #expect(sender.status == .pasted("Casa"))
        #expect(sender.status.message == "Colado em Casa")
        #expect(recorder.urls.count == 1 && recorder.urls.first?.scheme == "mural")
        let left = try FileManager.default.contentsOfDirectory(atPath: box.root.path(percentEncoded: false))
        #expect(left.isEmpty, "a pasta do rascunho saiu")

        sender.textDidChange()
        #expect(sender.status == .idle, "voltar a escrever tira a etiqueta")
    }

    @Test("Sem o Buvard para abrir, o envio falha e não deixa o rascunho")
    func openingFailureRemovesTheDraft() async throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        let sender = EditorDraftSender(outbox: box, pollInterval: .milliseconds(10)) { _ in throw Unavailable() }
        sender.send(document("Oi"))
        await sender.waitUntilSettled()
        #expect(sender.status == .failed("Não foi possível abrir o Buvard."))
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path(percentEncoded: false)).isEmpty)
    }

    @Test("Sem recibo no prazo, a espera acaba sem mensagem e o rascunho fica para a varredura")
    func waitingEndsAtTheLimit() async throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        let sender = EditorDraftSender(outbox: box, pollInterval: .milliseconds(5), watchLimit: .milliseconds(40)) { _ in }
        sender.send(document("Oi"))
        await sender.waitUntilSettled()
        #expect(sender.status == .idle)
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path(percentEncoded: false)).count == 1)
    }

    @Test("Galeria fechada sem colar: o auxiliar sai da espera, diz que foi cancelado por um tempo e limpa a pasta")
    func cancellationEndsTheWait() async throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        let sender = EditorDraftSender(outbox: box, pollInterval: .milliseconds(5), cancelledDisplay: .milliseconds(200)) { url in
            guard let id = EditorOutbox.draftID(from: url) else { throw Unavailable() }
            try box.markCancelled(id)
        }
        sender.send(document("Oi"))
        let clock = ContinuousClock()
        let limit = clock.now + .seconds(30)
        while sender.status != .cancelled, clock.now < limit { try await Task.sleep(for: .milliseconds(5)) }
        #expect(sender.status == .cancelled)
        #expect(sender.status.message == "Cancelado no Buvard")
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path(percentEncoded: false)).isEmpty)
        await sender.waitUntilSettled()
        #expect(sender.status == .idle, "a frase some depois de alguns segundos")
    }

    @Test("Voltar a escrever no auxiliar encerra a espera do Buvard")
    func editingEndsTheWait() async throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        let opened = Recorder()
        let sender = EditorDraftSender(outbox: box, pollInterval: .milliseconds(5)) { opened.urls.append($0) }
        sender.send(document("Oi"))
        let clock = ContinuousClock()
        let limit = clock.now + .seconds(30)
        while opened.urls.isEmpty, clock.now < limit { try await Task.sleep(for: .milliseconds(5)) }
        #expect(sender.status == .waiting)
        sender.textDidChange()
        #expect(sender.status == .idle)
        await sender.waitUntilSettled()
        // Um recibo que chegue depois não muda mais a etiqueta.
        let id = try #require(opened.urls.first.flatMap(EditorOutbox.draftID(from:)))
        try box.markDone(id, boardName: "Casa")
        try await Task.sleep(for: .milliseconds(30))
        #expect(sender.status == .idle)
    }

    @Test("Imagens demais: o envio diz o teto, sem abrir o Buvard nem deixar pasta")
    func tooManyImages() async throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        let sender = EditorDraftSender(outbox: box) { _ in Issue.record("não deveria abrir o Buvard") }
        let text = TextEditorDocument()
        let tiny = Data([0x89, 0x50, 0x4E, 0x47])
        text.insertImages((0...TextEditorDraft.maximumImageCount).map { _ in .data(tiny, fileExtension: "png") })
        sender.send(text)
        await sender.waitUntilSettled()
        #expect(sender.status == .failed(TextEditorDraft.Failure.tooManyImages(TextEditorDraft.maximumImageCount + 1).advice!))
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path(percentEncoded: false)).isEmpty)
    }

    @Test("Sem a pasta do grupo, o envio diz por quê")
    func noOutbox() {
        let sender = EditorDraftSender(outbox: nil) { _ in Issue.record("não deveria abrir nada") }
        sender.send(document("Oi"))
        #expect(sender.status == .failed("A pasta compartilhada com o Buvard não está disponível."))
    }
}

@Suite("Intervalo da conferência do envio")
struct EditorDraftSenderPollDelayTests {
    @Test("passado o primeiro minuto, a conferência fica 5 vezes mais espaçada")
    func slowsDown() {
        #expect(EditorDraftSender.pollDelay(base: .seconds(1), elapsed: .seconds(10)) == .seconds(1))
        #expect(EditorDraftSender.pollDelay(base: .seconds(1), elapsed: .seconds(61)) == .seconds(5))
    }

    @Test("a última espera é cortada no que falta para o prazo, nunca o passa")
    func lastWaitStopsAtTheDeadline() {
        #expect(EditorDraftSender.waitDelay(base: .seconds(1), elapsed: .seconds(10), remaining: .seconds(5)) == .seconds(1))
        #expect(EditorDraftSender.waitDelay(base: .seconds(1), elapsed: .seconds(10), remaining: .milliseconds(300)) == .milliseconds(300))
        #expect(EditorDraftSender.waitDelay(base: .seconds(1), elapsed: .seconds(61), remaining: .seconds(2)) == .seconds(2))
        #expect(EditorDraftSender.waitDelay(base: .seconds(1), elapsed: .seconds(10), remaining: .seconds(-1)) == .zero)
    }
}

@MainActor
@Suite("Prazo do envio")
struct EditorDraftSenderDeadlineTests {
    @Test("com intervalo bem maior que o prazo, a espera acaba no prazo e não no intervalo")
    func deadlineWinsOverInterval() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "Prazo-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sender = EditorDraftSender(outbox: EditorOutbox(root: root), pollInterval: .seconds(30), watchLimit: .milliseconds(100)) { _ in
        }
        let document = TextEditorDocument()
        document.text = "Oi"
        sender.send(document)
        let started = ContinuousClock.now
        await sender.waitUntilSettled()
        // A folga é grande porque um Mac ocupado atrasa a espera; o que separa os dois casos são os 30 s.
        #expect(ContinuousClock.now - started < .seconds(25), "sem o corte, esperaria o intervalo inteiro de 30 s")
        #expect(sender.status == .idle)
    }
}

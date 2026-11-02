import AppKit
import Foundation
import MuralKit
import Testing

@testable import MuralEditorKit

/// A caixa de saída do Editor do Mural: o endereço do pedido, o envio, o recibo do Mural e a limpeza.
@MainActor
@Suite("Caixa de saída do editor")
struct EditorOutboxTests {
    /// Com espaço no caminho, como a pasta do grupo (`~/Library/Group Containers/…`).
    private func outbox() throws -> EditorOutbox {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "Caixa de saída \(UUID().uuidString)/Outbox", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return EditorOutbox(root: root)
    }

    @Test("O endereço leva o id do rascunho e só um endereço do editor é aceito")
    func pasteURL() throws {
        let id = UUID()
        let url = EditorOutbox.pasteURL(for: id)
        #expect(url.absoluteString == "mural://paste?draft=\(id.uuidString)")
        #expect(EditorOutbox.draftID(from: url) == id)
        #expect(EditorOutbox.draftID(from: try #require(URL(string: "MURAL://PASTE?draft=\(id.uuidString)"))) == id)
        #expect(EditorOutbox.draftID(from: try #require(URL(string: "mural://abrir?draft=\(id.uuidString)"))) == nil)
        #expect(EditorOutbox.draftID(from: try #require(URL(string: "mural://paste?draft=nada"))) == nil)
        #expect(EditorOutbox.draftID(from: try #require(URL(string: "mural://paste"))) == nil)
        #expect(EditorOutbox.draftID(from: try #require(URL(string: "https://paste?draft=\(id.uuidString)"))) == nil)
    }

    @Test("Ida e volta pela caixa: o auxiliar envia, o Mural lê e grava o recibo, o auxiliar vê o recibo e limpa a pasta")
    func roundTrip() throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root.deletingLastPathComponent()) }
        let document = TextEditorDocument()
        document.text = "Comprar pão"
        let id = try box.send(document)
        #expect(box.receipt(for: id) == nil, "sem recibo antes de colar")

        let received = try TextEditorDraft.read(from: box.folder(for: id)).makeDocument(in: box.folder(for: id))
        #expect(received.text == "Comprar pão")
        let moment = Date(timeIntervalSince1970: 1_800_000_000)
        try box.markDone(id, boardName: "Casa", at: moment)
        #expect(box.receipt(for: id) == EditorOutbox.Receipt(boardName: "Casa", pastedAt: moment))

        box.remove(id)
        #expect(!FileManager.default.fileExists(atPath: box.folder(for: id).path(percentEncoded: false)), "a pasta sai depois do recibo")
        try box.markDone(id, boardName: "Casa")
        let folder = box.folder(for: id).path(percentEncoded: false)
        #expect(!FileManager.default.fileExists(atPath: folder), "o recibo não recria uma pasta apagada")
    }

    @Test("Um envio que falha não deixa pasta pela metade")
    func failedSendLeavesNothing() throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root.deletingLastPathComponent()) }
        let document = TextEditorDocument()
        document.insertImages([.file(box.root.appending(path: "sumiu.png"))])
        #expect(throws: TextEditorDraft.Failure.unreadableImage) { try box.send(document) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path(percentEncoded: false)).isEmpty)
    }

    @Test("A varredura apaga só os rascunhos com mais de um dia e deixa o que não é rascunho")
    func sweep() throws {
        let box = try outbox()
        defer { try? FileManager.default.removeItem(at: box.root.deletingLastPathComponent()) }
        let document = TextEditorDocument()
        document.text = "Oi"
        let old = try box.send(document)
        let recent = try box.send(document)
        let other = box.root.appending(path: "Outra coisa", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let now = Date()
        let twoDaysAgo = now.addingTimeInterval(-2 * 24 * 60 * 60)
        for folder in [box.folder(for: old), other] {
            try FileManager.default.setAttributes([.creationDate: twoDaysAgo], ofItemAtPath: folder.path(percentEncoded: false))
        }

        #expect(box.sweep(now: now) == 1)
        #expect(!FileManager.default.fileExists(atPath: box.folder(for: old).path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: box.folder(for: recent).path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: other.path(percentEncoded: false)))
    }
}

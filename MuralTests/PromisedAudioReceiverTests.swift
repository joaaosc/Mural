import Foundation
import Testing
import UniformTypeIdentifiers

@testable import Mural

@MainActor
struct PromisedAudioReceiverTests {
    private static let m4a = UTType("com.apple.m4a-audio") ?? .mpeg4Audio

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func copiaOAudioPrometidoComONomeSugerido() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let bytes = Data(repeating: 7, count: 2048)
        let provider = NSItemProvider()
        provider.suggestedName = "New Recording"
        provider.registerFileRepresentation(for: Self.m4a, visibility: .all) { completion in
            let source = FileManager.default.temporaryDirectory.appendingPathComponent("src-\(UUID().uuidString).m4a")
            try? bytes.write(to: source)
            completion(source, false, nil)
            return nil
        }
        let urls = try await PromisedAudioReceiver.stage([provider], in: directory)
        #expect(urls.count == 1)
        let url = try #require(urls.first)
        #expect(url.lastPathComponent == "New Recording.m4a")
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func ignoraProvedorSemAudio() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = NSItemProvider(item: "texto" as NSString, typeIdentifier: UTType.plainText.identifier)
        let urls = try await PromisedAudioReceiver.stage([provider], in: directory)
        #expect(urls.isEmpty)
    }

    @Test func nomeSugeridoComCaminhoOuVazioFicaSeguro() {
        #expect(PromisedAudioReceiver.fileName(suggested: "../x/Voz.m4a", type: Self.m4a) == "Voz.m4a")
        #expect(PromisedAudioReceiver.fileName(suggested: nil, type: Self.m4a) == "Gravação.m4a")
    }

    @Test func validadorRecusaQuandoHaArquivo() {
        #expect(PromisedAudioReceiver.shouldAcceptPromisedAudio(hasAudio: true, hasFileURL: false))
        #expect(!PromisedAudioReceiver.shouldAcceptPromisedAudio(hasAudio: true, hasFileURL: true))
        #expect(!PromisedAudioReceiver.shouldAcceptPromisedAudio(hasAudio: false, hasFileURL: false))
    }

    @Test("Folha do Gravador só fecha quando a entrega termina sem erro, e encaminha erro ao mural se já fechou")
    func voiceMemoSheetFinishRouting() {
        var inSheet: String?
        var dismissed = 0
        var forwarded: String?

        VoiceMemoSheet.finishPromisedReceive(
            message: nil, isSheetVisible: true, showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 },
            forwardToBoard: { forwarded = $0 })
        #expect(inSheet == nil && dismissed == 1 && forwarded == nil)

        VoiceMemoSheet.finishPromisedReceive(
            message: "Falha", isSheetVisible: true, showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 },
            forwardToBoard: { forwarded = $0 })
        #expect(inSheet == "Falha" && dismissed == 1 && forwarded == nil)

        inSheet = nil
        VoiceMemoSheet.finishPromisedReceive(
            message: "Falha tardia", isSheetVisible: false, showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 },
            forwardToBoard: { forwarded = $0 })
        #expect(inSheet == nil && dismissed == 1 && forwarded == "Falha tardia")

        forwarded = nil
        VoiceMemoSheet.finishPromisedReceive(
            message: nil, isSheetVisible: false, showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 },
            forwardToBoard: { forwarded = $0 })
        #expect(inSheet == nil && dismissed == 1 && forwarded == nil)
    }
}

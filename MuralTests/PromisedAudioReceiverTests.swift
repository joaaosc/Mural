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

    @Test("receive devolve .imported quando o importador cria cartão e .failed(nil) quando recusa")
    func receiveReflectsImporterOutcome() async {
        let bytes = Data(repeating: 3, count: 512)
        let makeProvider = { () -> NSItemProvider in
            let provider = NSItemProvider()
            provider.suggestedName = "Nota de Voz"
            provider.registerFileRepresentation(for: Self.m4a, visibility: .all) { completion in
                let source = FileManager.default.temporaryDirectory.appendingPathComponent("src-\(UUID().uuidString).m4a")
                try? bytes.write(to: source)
                completion(source, false, nil)
                return nil
            }
            return provider
        }

        let imported = await PromisedAudioReceiver.receive([makeProvider()]) { urls in
            !urls.isEmpty
        }
        #expect(imported == .imported)

        let rejected = await PromisedAudioReceiver.receive([makeProvider()]) { _ in
            false
        }
        #expect(rejected == .failed(nil))
    }

    @Test("Provedor que nunca responde falha no prazo e cancela o Progress")
    func receiveTimesOutAndCancelsProgress() async {
        let progress = Progress(totalUnitCount: 1)
        let provider = NSItemProvider()
        provider.suggestedName = "Travada"
        provider.registerFileRepresentation(for: Self.m4a, visibility: .all) { _ in
            progress
        }

        var importerCalled = false
        let outcome = await PromisedAudioReceiver.receive([provider], timeout: .milliseconds(50)) { _ in
            importerCalled = true
            return true
        }

        if case .failed(let message) = outcome {
            #expect(message?.contains("Travada") == true)
        } else {
            Issue.record("Esperava .failed no prazo esgotado, mas veio \(outcome)")
        }
        #expect(!importerCalled)
        #expect(progress.isCancelled)
    }

    @Test("Cancelar a entrega interrompe o Progress e não importa nada")
    func cancellingReceiveCancelsProgressAndSkipsImport() async {
        let progress = Progress(totalUnitCount: 1)
        let provider = NSItemProvider()
        provider.suggestedName = "Cancelada"
        provider.registerFileRepresentation(for: Self.m4a, visibility: .all) { _ in
            progress
        }

        var importerCalled = false
        let task = Task {
            await PromisedAudioReceiver.receive([provider], timeout: .seconds(10)) { _ in
                importerCalled = true
                return true
            }
        }

        // Espera a tarefa suspender dentro do carregamento do provedor antes de cancelar.
        await Task.yield()
        await Task.yield()
        task.cancel()

        let outcome = await task.value
        #expect(outcome == .cancelled)
        #expect(!importerCalled)
        #expect(progress.isCancelled)
    }

    @Test("ReceiveController fecha na hora e cancela a entrega antes do onDisappear")
    func receiveControllerBeginsClosingImmediately() async {
        let controller = VoiceMemoSheet.ReceiveController()
        let progress = Progress(totalUnitCount: 1)
        let provider = NSItemProvider()
        provider.suggestedName = "EmAndamento"
        provider.registerFileRepresentation(for: Self.m4a, visibility: .all) { _ in
            progress
        }

        var outcomeSeen: PromisedAudioReceiver.ReceiveOutcome?
        var touchedAfterClose = false
        controller.start {
            let outcome = await PromisedAudioReceiver.receive([provider], timeout: .seconds(10)) { _ in
                true
            }
            outcomeSeen = outcome
            guard controller.isOpen else { return }
            touchedAfterClose = true
        }

        let runningTask = controller.activeTask
        #expect(controller.isOpen)
        #expect(runningTask != nil)

        await Task.yield()
        await Task.yield()
        controller.beginClosing()

        #expect(!controller.isOpen)
        #expect(controller.activeTask == nil)
        await runningTask?.value
        #expect(outcomeSeen == .cancelled)
        #expect(!touchedAfterClose)
        #expect(progress.isCancelled)
    }

    @Test("Folha do Gravador só fecha quando importa; mostra erro próprio ou do mural sem fechar e ignora após fechamento")
    func voiceMemoSheetFinishRouting() {
        var inSheet: String?
        var dismissed = 0

        VoiceMemoSheet.finishPromisedReceive(
            outcome: .imported, isSheetOpen: true, boardError: nil,
            showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 })
        #expect(inSheet == nil && dismissed == 1)

        VoiceMemoSheet.finishPromisedReceive(
            outcome: .failed("Falha de entrega"), isSheetOpen: true, boardError: "Erro do mural",
            showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 })
        #expect(inSheet == "Falha de entrega" && dismissed == 1)

        inSheet = nil
        VoiceMemoSheet.finishPromisedReceive(
            outcome: .failed(nil), isSheetOpen: true, boardError: "Erro do mural",
            showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 })
        #expect(inSheet == "Erro do mural" && dismissed == 1)

        inSheet = nil
        VoiceMemoSheet.finishPromisedReceive(
            outcome: .failed(nil), isSheetOpen: true, boardError: nil,
            showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 })
        #expect(inSheet != nil && dismissed == 1)

        inSheet = nil
        VoiceMemoSheet.finishPromisedReceive(
            outcome: .cancelled, isSheetOpen: true, boardError: nil,
            showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 })
        #expect(inSheet == nil && dismissed == 1)

        inSheet = nil
        VoiceMemoSheet.finishPromisedReceive(
            outcome: .failed("Falha durante o fechamento"), isSheetOpen: false, boardError: "Erro",
            showInSheet: { inSheet = $0 }, dismissSheet: { dismissed += 1 })
        #expect(inSheet == nil && dismissed == 1)
    }
}

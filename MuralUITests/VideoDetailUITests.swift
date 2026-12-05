import AVFoundation
import AppKit
import XCTest

/// A página de detalhe de um cartão de vídeo: monta o player do AppKit, responde ao botão de tocar e volta ao mural sem queda
/// (o `VideoPlayer` do SwiftUI derrubava o app na montagem).
final class VideoDetailUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(dark: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments =
            ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"] + (dark ? ["-appAppearance", "dark"] : [])
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        let exampleCard = app.buttons["The Cottage"].firstMatch
        if !exampleCard.waitForExistence(timeout: 2) {
            let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
            XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo aparece na barra lateral")
            draftEntry.click()
            XCTAssertTrue(exampleCard.waitForExistence(timeout: 10), "o rascunho de exemplo abre no mural")
            app.buttons["murals-sidebar-button"].firstMatch.click()
            XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
        }
        return app
    }

    @MainActor
    private func attachWindow(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testVideoDetailOpensPlaysAndReopensLight() async throws { try await runScenario(dark: false) }

    @MainActor
    func testVideoDetailOpensPlaysAndReopensDark() async throws { try await runScenario(dark: true) }

    @MainActor
    private func runScenario(dark: Bool) async throws {
        let app = launch(dark: dark)
        let tag = dark ? "escuro" : "claro"
        let url = try await Self.makeVideo(named: "video-detalhe")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["video-detalhe"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "⌘V com arquivo de vídeo cria um cartão")

        for round in 1...2 {
            card.click()
            let back = app.buttons["Voltar"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 5), "a página do vídeo abre (rodada \(round))")
            let area = app.descendants(matching: .any)["Vídeo video-detalhe"].firstMatch
            XCTAssertTrue(area.waitForExistence(timeout: 10), "a área do vídeo existe (rodada \(round))")
            // O player do AppKit expõe o tocar/pausar como caixa de seleção (valor 0 parado, 1 tocando), com o rótulo no idioma do
            // Mac que roda o teste; os controles se escondem sem o ponteiro em cima, então o ponteiro vai à área antes.
            area.hover()
            let playLabels = ["play/pause", "reproduzir/pausar"]
            let play = area.checkBoxes.matching(NSPredicate(format: "label IN %@", playLabels)).firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 10), "o botão de tocar existe (rodada \(round))")
            play.click()
            let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 1"), object: play)
            XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 5), .completed, "o botão de tocar responde (rodada \(round))")
            if round == 1 { attachWindow(app, named: "video-detalhe-\(tag)") }
            back.click()
            XCTAssertTrue(card.waitForExistence(timeout: 5), "voltou ao mural (rodada \(round))")
        }
    }

    /// Vídeo de 6 s (64×64, 5 quadros por segundo) gerado no teste: nenhum vídeo é versionado.
    private static func makeVideo(named name: String) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).mov")
        try? FileManager.default.removeItem(at: url)
        let side = 64
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: side, AVVideoHeightKey: side])
        let attributes = CVPixelBufferCreationAttributes(
            pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
            size: CVImageSize(width: side, height: side))
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: attributes)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<30 {
            var pixels = try CVMutablePixelBuffer(attributes)
            pixels.accessUnsafeMutableRawPlaneBytes { planes in
                for plane in planes { memset(plane.bytes.baseAddress, Int32(40 + frame * 6), plane.bytes.count) }
            }
            try await receiver.append(CVReadOnlyPixelBuffer(pixels), with: CMTime(value: Int64(frame), timescale: 5))
        }
        receiver.finish()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, "\(String(describing: writer.error))")
        return url
    }
}

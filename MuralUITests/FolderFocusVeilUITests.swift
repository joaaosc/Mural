import AppKit
import XCTest

/// O esmaecimento do mural com a prévia de uma pasta aberta: os cartões de fora continuam clicáveis (para o XCUITest e para o
/// Controle por Voz) e esmaecem, os da prévia também respondem ao clique, e o fundo do mural fica como estava.
final class FolderFocusVeilUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private static let folderName = "The Cottage"
    /// Um cartão do mural, longe da prévia (que abre à direita da pasta).
    private static let outsideName = "Today"
    /// Um cartão de dentro da pasta, mostrado na prévia.
    private static let peekChildName = "Meeting Notes – Andrea and Jasmine"

    @MainActor
    private func launch(_ preferences: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"] + preferences
        app.launch()
        app.activate()
        openExampleBoardIfNeeded(in: app)
        app.assertDefaultWindowSize()
        // Começa com o ponteiro embaixo, no vazio: o herdado do teste anterior pode estar sobre uma pasta.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        return app
    }

    @MainActor
    private func openExampleBoardIfNeeded(in app: XCUIApplication) {
        let exampleCard = app.buttons[Self.folderName].firstMatch
        let back = app.buttons["Voltar"].firstMatch
        if exampleCard.waitForExistence(timeout: 2) || back.exists { return }
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        XCTAssertTrue(exampleCard.waitForExistence(timeout: 10), "o rascunho de exemplo deveria abrir no mural")
        // Com a barra lateral fechada, o mural ocupa a janela inteira.
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        XCTAssertTrue(sidebarButton.waitForExistence(timeout: 5))
        sidebarButton.click()
        XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
    }

    /// Passa o ponteiro sobre a pasta e espera a prévia abrir e a entrada dela terminar.
    @MainActor
    private func openPeek(in app: XCUIApplication) -> XCUIElement {
        let folder = app.buttons[Self.folderName].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        folder.hover()
        let peek = app.descendants(matching: .any).matching(identifier: "folder-peek").firstMatch
        XCTAssertTrue(peek.waitForExistence(timeout: 5), "a prévia deveria abrir com o ponteiro sobre a pasta")
        // A entrada da prévia e do esmaecimento dura 0,25 s.
        Thread.sleep(forTimeInterval: 0.8)
        return peek
    }

    @MainActor
    private func attach(_ screenshot: XCUIScreenshot, named name: String) {
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Com a prévia aberta, um cartão de fora da pasta e um de dentro da prévia têm ponto de clique e abrem ao clique.
    @MainActor
    func testCardsStayClickableWithPeekOpen() throws {
        let app = launch()
        let back = app.buttons["Voltar"].firstMatch
        let outside = app.buttons[Self.outsideName].firstMatch
        XCTAssertTrue(outside.waitForExistence(timeout: 10))

        _ = openPeek(in: app)
        attach(app.windows.firstMatch.screenshot(), named: "Prévia aberta, mural esmaecido")
        XCTAssertTrue(app.descendants(matching: .any)["board-canvas"].firstMatch.isHittable, "o mural tem ponto de clique")
        XCTAssertTrue(outside.isHittable, "o cartão de fora da pasta continua com ponto de clique")
        let child = app.buttons[Self.peekChildName].firstMatch
        XCTAssertTrue(child.isHittable, "o cartão da prévia tem ponto de clique")

        // O clique no cartão de fora chega a ele com o esmaecimento ainda na tela: o ponteiro acabou de sair da pasta.
        outside.click()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "o clique no cartão de fora o abre")
        back.click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()

        _ = openPeek(in: app)
        let reopenedChild = app.buttons[Self.peekChildName].firstMatch
        XCTAssertTrue(reopenedChild.isHittable)
        reopenedChild.click()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "o clique no cartão da prévia o abre")
    }

    @MainActor
    func testVeilDimsCardsButNotTheBoardBackgroundLight() throws {
        try checkVeil(appearance: "light")
    }

    @MainActor
    func testVeilDimsCardsButNotTheBoardBackgroundDark() throws {
        try checkVeil(appearance: "dark")
    }

    /// Compara a janela antes e com a prévia aberta: o cartão de fora esmaece e o fundo do mural (longe de todo cartão, da
    /// prévia e das barras) fica igual. Uma camada da cor do mural por cima de tudo mudaria o fundo, que deixa passar o material
    /// da janela.
    @MainActor
    private func checkVeil(appearance: String) throws {
        let app = launch(["-appAppearance", appearance])
        let window = app.windows.firstMatch
        let outside = app.buttons[Self.outsideName].firstMatch
        XCTAssertTrue(outside.waitForExistence(timeout: 10))
        // Os cartões do mural, com folga para a sombra: o fundo é o que fica fora deles.
        let cards = window.buttons.allElementsBoundByIndex.map { $0.frame.insetBy(dx: -24, dy: -24) }
        let outsideFrame = outside.frame
        Thread.sleep(forTimeInterval: 0.5)
        let beforeShot = window.screenshot()
        attach(beforeShot, named: "Antes da prévia (\(appearance))")

        let peek = openPeek(in: app)
        let peekFrame = peek.frame.insetBy(dx: -24, dy: -24)
        let duringShot = window.screenshot()
        attach(duringShot, named: "Prévia aberta, mural esmaecido (\(appearance))")

        let before = try XCTUnwrap(Bitmap(beforeShot.image))
        let during = try XCTUnwrap(Bitmap(duringShot.image))
        let windowFrame = window.frame
        let scale = CGFloat(before.width) / windowFrame.width

        // O fundo: uma grade de pontos na área do mural (sem a barra da janela em cima e a barra de criar cartões embaixo).
        var samples = 0
        var changed = 0
        var y = windowFrame.minY + 80
        while y < windowFrame.maxY - 110 {
            var x = windowFrame.minX + 16
            while x < windowFrame.maxX - 16 {
                let point = CGPoint(x: x, y: y)
                if !peekFrame.contains(point), !cards.contains(where: { $0.contains(point) }) {
                    let pixel = CGPoint(x: (x - windowFrame.minX) * scale, y: (y - windowFrame.minY) * scale)
                    samples += 1
                    if before.distance(to: during, at: pixel) > 4 { changed += 1 }
                }
                x += 12
            }
            y += 12
        }

        // O cartão de fora: a média de cada canal no miolo dele.
        let patch = outsideFrame.insetBy(dx: 6, dy: 6)
        let patchInPixels = CGRect(
            x: (patch.minX - windowFrame.minX) * scale, y: (patch.minY - windowFrame.minY) * scale,
            width: patch.width * scale, height: patch.height * scale)
        let cardBefore = before.average(in: patchInPixels)
        let cardDuring = during.average(in: patchInPixels)
        let cardChange = zip(cardBefore, cardDuring).map { abs($0 - $1) }.max() ?? 0

        let report = """
            aparência: \(appearance)
            fundo: \(changed) de \(samples) pontos mudaram mais de 4/255
            cartão "\(Self.outsideName)" (média RGB 0–255): antes \(cardBefore.map { Int($0.rounded()) }), \
            com a prévia \(cardDuring.map { Int($0.rounded()) }), maior mudança \(Int(cardChange.rounded()))
            """
        let text = XCTAttachment(string: report)
        text.name = "Medidas (\(appearance))"
        text.lifetime = .keepAlways
        add(text)

        XCTAssertGreaterThan(samples, 500, "a grade deveria achar fundo livre: \(report)")
        XCTAssertLessThan(Double(changed) / Double(samples), 0.02, "o fundo do mural não deveria mudar: \(report)")
        XCTAssertGreaterThan(cardChange, 6, "o cartão de fora deveria esmaecer: \(report)")
    }
}

/// Os pixels de uma captura em RGBA de 8 bits (sRGB), para ler e comparar cores.
private struct Bitmap {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init?(_ image: NSImage) {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard
                let context = CGContext(
                    data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.width = width
        self.height = height
        bytes = buffer
    }

    /// RGB do pixel em `point` (origem no canto de cima, à esquerda, como os quadros do XCUITest).
    func rgb(at point: CGPoint) -> [Double] {
        let x = min(max(Int(point.x), 0), width - 1)
        let y = min(max(Int(point.y), 0), height - 1)
        let index = (y * width + x) * 4
        return [Double(bytes[index]), Double(bytes[index + 1]), Double(bytes[index + 2])]
    }

    /// A maior diferença entre os canais dos dois bitmaps no mesmo pixel, de 0 a 255.
    func distance(to other: Bitmap, at point: CGPoint) -> Double {
        zip(rgb(at: point), other.rgb(at: point)).map { abs($0 - $1) }.max() ?? 0
    }

    /// A média de cada canal RGB num retângulo, de 0 a 255.
    func average(in rect: CGRect) -> [Double] {
        var sum = [0.0, 0.0, 0.0]
        var count = 0.0
        var y = rect.minY
        while y < rect.maxY {
            var x = rect.minX
            while x < rect.maxX {
                let color = rgb(at: CGPoint(x: x, y: y))
                for channel in 0..<3 { sum[channel] += color[channel] }
                count += 1
                x += 2
            }
            y += 2
        }
        return count > 0 ? sum.map { $0 / count } : sum
    }
}

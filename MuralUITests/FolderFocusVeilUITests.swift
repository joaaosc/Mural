import AppKit
import XCTest

/// O esmaecimento do mural com a prévia de uma pasta aberta: os cartões de fora continuam clicáveis (para o XCUITest e para o
/// Controle por Voz) e esmaecem junto com o fundo do mural, por igual, e os da prévia também respondem ao clique.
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
        app.launchInPortuguese()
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

    /// O miolo de um cartão em pixels da captura, com a média de cada canal.
    @MainActor
    private func patchAverage(_ frame: CGRect, in bitmap: Bitmap, window: CGRect) -> [Double] {
        let scale = CGFloat(bitmap.width) / window.width
        let patch = frame.insetBy(dx: 6, dy: 6)
        return bitmap.average(
            in: CGRect(
                x: (patch.minX - window.minX) * scale, y: (patch.minY - window.minY) * scale, width: patch.width * scale,
                height: patch.height * scale))
    }

    /// O ponteiro passa para a prévia (a saída adiada é cancelada e ela fica) e depois sai para o vazio: a prévia fecha e, em
    /// nenhuma captura da saída (a espera de 0,15 s e o véu sumindo em 0,25 s), a pasta aparece esmaecida.
    @MainActor
    func testFolderNeverDimsWhileLeavingFocus() throws {
        let app = launch()
        let window = app.windows.firstMatch
        let folder = app.buttons[Self.folderName].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        let windowFrame = window.frame
        let folderFrame = folder.frame
        let resting = try XCTUnwrap(Bitmap(window.screenshot().image))

        let peek = openPeek(in: app)
        let lit = try XCTUnwrap(Bitmap(window.screenshot().image))
        // O ponteiro atravessa o vão até um cartão da prévia: a saída adiada da pasta é cancelada.
        app.buttons[Self.peekChildName].firstMatch.hover()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(peek.exists, "a prévia fecha com o ponteiro indo para ela")

        // Sai para o vazio à direita, embaixo da prévia. O caminho até a barra de baixo passa por "ACME Premises", que entra em
        // foco de verdade e esmaece esta pasta: não seria a saída do foco que o teste mede. Na janela de 1240 × 800 a prévia
        // desce até uns 75 % da altura (os post-its dela ficam à direita), então o ponto de saída fica abaixo dela, a 86 %.
        let child = app.buttons[Self.peekChildName].firstMatch.frame
        let exit = CGVector(dx: 0.93, dy: 0.86)
        let target = CGPoint(x: windowFrame.minX + windowFrame.width * exit.dx, y: windowFrame.minY + windowFrame.height * exit.dy)
        let others = app.buttons.allElementsBoundByIndex.filter { ($0.value as? String)?.hasSuffix("itens") == true }
            .map(\.frame).filter { $0 != folderFrame }
        for step in 0...40 {
            let t = CGFloat(step) / 40
            let point = CGPoint(x: child.midX + (target.x - child.midX) * t, y: child.midY + (target.y - child.midY) * t)
            XCTAssertFalse(others.contains { $0.contains(point) }, "o caminho da saída passa por outra pasta em \(point)")
        }
        window.coordinate(withNormalizedOffset: exit).hover()
        var shots: [XCUIScreenshot] = []
        let start = Date()
        while Date().timeIntervalSince(start) < 1.2 { shots.append(window.screenshot()) }
        XCTAssertTrue(peek.waitForNonExistence(timeout: 3), "a prévia fecha com o ponteiro longe da pasta e dela")

        // Cada captura da saída fica perto da pasta em repouso ou da pasta acesa; esmaecida, ela se afasta das duas.
        let restingAverage = patchAverage(folderFrame, in: resting, window: windowFrame)
        let litAverage = patchAverage(folderFrame, in: lit, window: windowFrame)
        func distance(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { abs($0 - $1) }.max() ?? 0 }
        var worst = 0.0
        var worstIndex = 0
        for (index, shot) in shots.enumerated() {
            let bitmap = try XCTUnwrap(Bitmap(shot.image))
            let average = patchAverage(folderFrame, in: bitmap, window: windowFrame)
            let change = min(distance(average, restingAverage), distance(average, litAverage))
            if change > worst {
                worst = change
                worstIndex = index
            }
        }
        if !shots.isEmpty { attach(shots[worstIndex], named: "Captura da saída mais distante (\(worstIndex + 1) de \(shots.count))") }
        let report = """
            pasta em repouso \(restingAverage.map { Int($0.rounded()) }), acesa \(litAverage.map { Int($0.rounded()) })
            \(shots.count) capturas em 1,2 s; maior distância \(Int(worst.rounded())) na captura \(worstIndex + 1)
            """
        let text = XCTAttachment(string: report)
        text.name = "Medidas da saída"
        text.lifetime = .keepAlways
        add(text)
        XCTAssertGreaterThan(shots.count, 2, "poucas capturas para cobrir a saída: \(report)")
        XCTAssertLessThan(worst, 6, "a pasta esmaeceu na saída do foco: \(report)")
    }

    /// Com o ponteiro no vazio e sem prévia, o cartão de fora tem a mesma cor de antes: nenhum véu ficou preso no mural.
    @MainActor
    private func assertNoVeilLeft(in app: XCUIApplication, reference: Bitmap, outsideFrame: CGRect, _ step: String) throws {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        let peek = app.descendants(matching: .any).matching(identifier: "folder-peek").firstMatch
        XCTAssertTrue(peek.waitForNonExistence(timeout: 3), "a prévia ficou aberta \(step)")
        // O véu leva 0,25 s para sumir.
        Thread.sleep(forTimeInterval: 0.8)
        let shot = window.screenshot()
        attach(shot, named: "Mural \(step)")
        let now = try XCTUnwrap(Bitmap(shot.image))
        let before = patchAverage(outsideFrame, in: reference, window: window.frame)
        let after = patchAverage(outsideFrame, in: now, window: window.frame)
        let change = zip(before, after).map { abs($0 - $1) }.max() ?? 0
        XCTAssertLessThan(
            change, 6,
            "o cartão de fora ficou esmaecido \(step): antes \(before.map { Int($0) }), agora \(after.map { Int($0) })")
    }

    /// O cartão de fora em repouso, depois de o mural assentar: a referência para "nenhum véu".
    @MainActor
    private func restingReference(in app: XCUIApplication) throws -> (Bitmap, CGRect) {
        let outside = app.buttons[Self.outsideName].firstMatch
        XCTAssertTrue(outside.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        return (try XCTUnwrap(Bitmap(app.windows.firstMatch.screenshot().image)), outside.frame)
    }

    /// Abrir a pasta com a prévia aberta: a página cobre o mural e, na volta, o véu não está preso nele.
    @MainActor
    func testOpeningFolderWithPeekOpenLeavesNoVeil() throws {
        let app = launch()
        let (reference, outsideFrame) = try restingReference(in: app)
        _ = openPeek(in: app)
        app.buttons[Self.folderName].firstMatch.click()
        let back = app.buttons["Voltar"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "o clique na pasta a abre")
        back.click()
        XCTAssertTrue(app.buttons[Self.outsideName].firstMatch.waitForExistence(timeout: 5))
        try assertNoVeilLeft(in: app, reference: reference, outsideFrame: outsideFrame, "depois de abrir a pasta e voltar")
    }

    /// A aba muda com a prévia aberta e o ponteiro sobre a pasta (⌘N cria um mural numa aba nova, tudo pelo teclado) e volta:
    /// nada de véu preso no mural.
    @MainActor
    func testSwitchingTabsWithPeekOpenLeavesNoVeil() throws {
        let app = launch()
        let (reference, outsideFrame) = try restingReference(in: app)
        let peek = openPeek(in: app)
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.textFields["Nome do mural"].firstMatch.waitForExistence(timeout: 5))
        // Sem clicar no campo: o ponteiro continua sobre a pasta, e o véu, montado.
        app.typeText("Mural B")
        XCTAssertTrue(peek.exists, "a prévia deveria seguir aberta até a troca de aba")
        app.typeText("\r")
        let tabs = app.buttons.matching(identifier: "board-tab")
        let tabB = tabs.matching(NSPredicate(format: "label == %@", "Mural B")).firstMatch
        XCTAssertTrue(tabB.waitForExistence(timeout: 10), "o mural B abre numa aba nova")
        XCTAssertTrue(app.buttons[Self.folderName].firstMatch.waitForNonExistence(timeout: 5), "a aba nova fica na frente")
        app.typeKey(.tab, modifierFlags: [.control, .shift])
        XCTAssertTrue(app.buttons[Self.folderName].firstMatch.waitForExistence(timeout: 5), "⌃⇧Tab volta ao rascunho")
        try assertNoVeilLeft(in: app, reference: reference, outsideFrame: outsideFrame, "depois de trocar de aba e voltar")
    }

    /// Depois de ir a outra aba e voltar (o mural da aba é refeito), o ponteiro sobre a pasta abre a prévia de novo.
    ///
    /// Cuidado do próprio XCUITest: digitar num campo esconde o ponteiro até ele se mexer, e se o primeiro gesto de ponteiro
    /// do teste depois de digitar o leva a OUTRO ponto, nenhum `onHover` do app volta a disparar (nem na barra da janela),
    /// com ou sem troca de aba, também na `main`. Por isso o ponteiro fica embaixo durante a digitação e o primeiro gesto
    /// depois dela é ali mesmo.
    @MainActor
    func testPeekOpensAgainAfterTabRoundTrip() throws {
        let app = launch()
        let folder = app.buttons[Self.folderName].firstMatch
        let bottom = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
        let peek = openPeek(in: app)
        bottom.hover()
        XCTAssertTrue(peek.waitForNonExistence(timeout: 3))
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.textFields["Nome do mural"].firstMatch.waitForExistence(timeout: 5))
        app.typeText("Mural B\r")
        let tabB = app.buttons.matching(identifier: "board-tab").matching(NSPredicate(format: "label == %@", "Mural B"))
        XCTAssertTrue(tabB.firstMatch.waitForExistence(timeout: 10), "o mural B abre numa aba nova")
        XCTAssertTrue(folder.waitForNonExistence(timeout: 5))
        app.typeKey(.tab, modifierFlags: [.control, .shift])
        XCTAssertTrue(folder.waitForExistence(timeout: 5), "⌃⇧Tab volta ao rascunho")
        bottom.hover()
        Thread.sleep(forTimeInterval: 0.5)
        _ = openPeek(in: app)
    }

    /// Shift + arrastar do vazio até a pasta, parando nela: o laço de seleção não deixa véu no mural.
    @MainActor
    func testMarqueeOverFolderLeavesNoVeil() throws {
        let app = launch()
        let window = app.windows.firstMatch
        let (reference, outsideFrame) = try restingReference(in: app)
        let folder = app.buttons[Self.folderName].firstMatch
        let folderFrame = folder.frame
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: x - window.frame.minX, dy: y - window.frame.minY))
        }
        // Do vazio logo abaixo da pasta até o meio dela, parando lá com o botão apertado.
        let start = point(folderFrame.midX, folderFrame.maxY + 12)
        let end = point(folderFrame.midX, folderFrame.midY)
        XCUIElement.perform(withKeyModifiers: .shift) {
            start.click(forDuration: 0.3, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.6)
        }
        try assertNoVeilLeft(in: app, reference: reference, outsideFrame: outsideFrame, "depois do laço sobre a pasta")
    }

    @MainActor
    func testVeilDimsCardsAndBackgroundEvenlyLight() throws {
        try checkVeil(appearance: "light")
    }

    @MainActor
    func testVeilDimsCardsAndBackgroundEvenlyDark() throws {
        try checkVeil(appearance: "dark")
    }

    /// Compara a janela antes e com a prévia aberta: o cartão de fora esmaece e o fundo do mural (longe de todo cartão, da
    /// prévia e das barras) muda por igual em toda a janela, sem a borda de um véu que não chegasse até o fim do fundo.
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
        var changes: [Double] = []
        var y = windowFrame.minY + 80
        while y < windowFrame.maxY - 110 {
            var x = windowFrame.minX + 16
            while x < windowFrame.maxX - 16 {
                let point = CGPoint(x: x, y: y)
                if !peekFrame.contains(point), !cards.contains(where: { $0.contains(point) }) {
                    let pixel = CGPoint(x: (x - windowFrame.minX) * scale, y: (y - windowFrame.minY) * scale)
                    samples += 1
                    changes.append(before.distance(to: during, at: pixel))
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

        let spread = (changes.min() ?? 0)...(changes.max() ?? 0)
        let report = """
            aparência: \(appearance)
            fundo: \(samples) pontos, mudança de \(Int(spread.lowerBound)) a \(Int(spread.upperBound)) (0–255)
            cartão "\(Self.outsideName)" (média RGB 0–255): antes \(cardBefore.map { Int($0.rounded()) }), \
            com a prévia \(cardDuring.map { Int($0.rounded()) }), maior mudança \(Int(cardChange.rounded()))
            """
        let text = XCTAttachment(string: report)
        text.name = "Medidas (\(appearance))"
        text.lifetime = .keepAlways
        add(text)

        XCTAssertGreaterThan(samples, 500, "a grade deveria achar fundo livre: \(report)")
        // Por igual: a menor e a maior mudança do fundo ficam perto uma da outra (o fundo é um degradê leve).
        XCTAssertLessThan(spread.upperBound - spread.lowerBound, 8, "o fundo deveria esmaecer por igual: \(report)")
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

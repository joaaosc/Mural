import XCTest

/// A página de uma pasta grande (a "Fixture Folder 1" do perfil de desempenho, ~530 cartões): abre, rola até o fim com o último
/// cartão clicável e volta para a mesma posição. Só monta os cartões perto da área visível; o elemento `folder-page-diagnostics`
/// (só nos testes) diz quantos cartões completos estão na árvore.
final class FolderPageUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// O que o elemento de diagnóstico diz (`mounted=N|total=M|...`).
    private struct Diagnostics {
        let fields: [String: String]

        init?(label: String) {
            var parsed: [String: String] = [:]
            for part in label.split(separator: "|", omittingEmptySubsequences: false) {
                guard let equals = part.firstIndex(of: "=") else { return nil }
                parsed[String(part[part.startIndex..<equals])] = String(part[part.index(after: equals)...])
            }
            fields = parsed
        }

        var mounted: Int { Int(fields["mounted"] ?? "") ?? -1 }
        var total: Int { Int(fields["total"] ?? "") ?? -1 }
        var last: String { fields["last"] ?? "" }
        var lastMounted: Bool { fields["lastMounted"] == "1" }
        var mid: String { fields["mid"] ?? "" }
        var half: String { fields["half"] ?? "" }
    }

    /// Abre a fixture de desempenho (biblioteca isolada, nunca a real) e entra na "Fixture Folder 1" pelo Abrir Rápido: a pasta
    /// "Fixture Folder 2" mora dentro dela, e ↩ abre a pasta de fora.
    @MainActor
    private func launchInsideFixtureFolder() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-manualTesting", "-performanceFixture"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        if !folder.waitForExistence(timeout: 2) {
            let entry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 20), "o mural da fixture deveria aparecer na barra lateral")
            entry.click()
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 20), "a fixture deveria abrir")
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        if sidebarButton.waitForExistence(timeout: 5), app.descendants(matching: .any)["welcome-draft-entry"].firstMatch.exists {
            sidebarButton.click()
        }
        openFixtureFolderByQuickOpen(in: app)
        return app
    }

    /// Abre o Abrir Rápido e escolhe a primeira linha para `query`: a pasta abre (ou já está aberta) e o cartão é centralizado e
    /// marcado. A rolagem da roda do mouse simulada não chega à página no XCUITest, então a busca é o jeito de ir a um ponto
    /// fundo da pasta; ela usa o quadro do arranjo, que existe mesmo com o cartão fora da árvore.
    @MainActor
    private func openByQuickOpen(_ query: String, in app: XCUIApplication) {
        app.typeKey("k", modifierFlags: .command)
        let field = app.textFields["quick-open-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "⌘K abre o painel")
        field.typeText(query)
        let row = app.buttons["quick-open-row-0"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "↩ fecha o painel")
    }

    @MainActor
    private func openFixtureFolderByQuickOpen(in app: XCUIApplication) {
        openByQuickOpen("Fixture Folder 2", in: app)
        XCTAssertTrue(app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 10), "a pasta abriu")
    }

    @MainActor
    private func diagnostics(in app: XCUIApplication) -> Diagnostics? {
        let element = app.descendants(matching: .any)["folder-page-diagnostics"].firstMatch
        guard element.exists else { return nil }
        return Diagnostics(label: element.label)
    }

    /// Espera pela condição (até `timeout`), olhando o diagnóstico a cada 0,2 s.
    @MainActor
    private func wait(
        _ app: XCUIApplication, timeout: TimeInterval = 30, until condition: (Diagnostics) -> Bool
    ) -> Diagnostics? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let current = diagnostics(in: app), condition(current) { return current }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return nil
    }

    @MainActor
    private func attachWindow(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Pasta com centenas de itens: monta só uma parte; indo ao último cartão (pela busca), ele existe, está montado, à vista e
    /// recebe o clique, e a maior parte da pasta continua fora da árvore.
    @MainActor
    func testLargeFolderMountsOnlyWhatShowsAndLastCardIsClickable() throws {
        let app = launchInsideFixtureFolder()
        let opened = try XCTUnwrap(wait(app) { $0.total > 0 }, "a página da pasta deveria expor o diagnóstico")
        XCTAssertGreaterThan(opened.total, 300, "a pasta da fixture tem centenas de cartões: \(opened)")
        // Só uma parte dos cartões entra na árvore (antes, todos entravam); o resto é espaço vazio do mesmo tamanho.
        XCTAssertLessThan(opened.mounted, opened.total / 2, "a pasta aberta monta só o que aparece: \(opened)")
        XCTAssertGreaterThan(opened.mounted, 0)
        XCTAssertFalse(opened.lastMounted, "o último cartão está longe da área visível: \(opened)")
        attachWindow(of: app, named: "Pasta aberta")
        let evidence = XCTAttachment(string: "cartões completos montados ao abrir: \(opened.mounted) de \(opened.total)")
        evidence.name = "Contagem ao abrir"
        evidence.lifetime = .keepAlways
        add(evidence)

        openByQuickOpen(opened.last, in: app)
        let atEnd = try XCTUnwrap(wait(app) { $0.lastMounted }, "o último cartão deveria ser montado ao rolar até ele")
        XCTAssertLessThan(atEnd.mounted, atEnd.total / 2, "e o resto continua fora: \(atEnd)")
        let last = app.buttons[opened.last].firstMatch
        let shown = NSPredicate { _, _ in last.exists && last.isHittable }
        wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 15)
        XCTAssertTrue(last.isHittable, "o último cartão está à vista e recebe o clique: \(last.frame)")
        attachWindow(of: app, named: "Fim da pasta")
        // O Abrir Rápido o marcou (o seletor de ⌘ está ativo): o cartão marcado é o que o clique alcança.
        XCTAssertTrue(last.isSelected, "o cartão marcado é o último")
    }

    /// Vai a um cartão fundo da pasta, abre-o e volta: a página reaparece na mesma posição (o cartão volta ao mesmo lugar da
    /// janela). A restauração usa o quadro do arranjo, que existe mesmo com o cartão fora da árvore.
    @MainActor
    func testReturningToTheFolderRestoresTheScrollPosition() throws {
        let app = launchInsideFixtureFolder()
        let opened = try XCTUnwrap(wait(app) { $0.total > 0 }, "a página da pasta deveria expor o diagnóstico")
        // Um cartão no meio da pasta, longe do topo.
        let target = opened.half
        openByQuickOpen(target, in: app)
        let card = app.buttons[target].firstMatch
        let shown = NSPredicate { _, _ in card.exists && card.isHittable }
        wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 15)
        XCTAssertTrue(card.isHittable, "o cartão fundo está à vista: \(card.frame)")
        let window = app.windows.firstMatch
        // Espera a rolagem assentar (o cartão do meio da faixa não muda por 1,5 s).
        var settled = try XCTUnwrap(diagnostics(in: app))
        var stableSince = Date()
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, Date().timeIntervalSince(stableSince) < 1.5 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            guard let now = diagnostics(in: app) else { continue }
            if now.mid != settled.mid {
                settled = now
                stableSince = Date()
            }
        }
        XCTAssertNotEqual(settled.mid, opened.mid, "a pasta rolou até o cartão")
        let before = card.frame.minY - window.frame.minY
        attachWindow(of: app, named: "Antes de abrir o cartão")

        // Sem o seletor de ⌘ (o Abrir Rápido o ligou), o clique abre o cartão.
        let cancel = app.descendants(matching: .any)["selection-bar"].buttons["Cancelar"].firstMatch
        if cancel.waitForExistence(timeout: 3) { cancel.click() }
        let info = app.buttons["Informações da pasta"].firstMatch
        card.click()
        XCTAssertTrue(info.waitForNonExistence(timeout: 10), "o cartão abriu por cima da pasta")
        app.buttons["Voltar"].firstMatch.click()
        XCTAssertTrue(info.waitForExistence(timeout: 10), "voltou para a pasta")

        let back = NSPredicate { _, _ in card.exists && card.isHittable }
        wait(for: [XCTNSPredicateExpectation(predicate: back, object: nil)], timeout: 15)
        XCTAssertTrue(card.isHittable, "o cartão voltou à vista: \(card.frame)")
        // A restauração é assíncrona: espera o cartão chegar ao lugar de antes.
        let placed = NSPredicate { _, _ in abs((card.frame.minY - window.frame.minY) - before) < 40 }
        wait(for: [XCTNSPredicateExpectation(predicate: placed, object: nil)], timeout: 15)
        attachWindow(of: app, named: "Depois de voltar")
        XCTAssertEqual(card.frame.minY - window.frame.minY, before, accuracy: 40, "a posição de leitura voltou")
    }
}

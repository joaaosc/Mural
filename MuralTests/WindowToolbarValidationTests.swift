import AppKit
import Foundation
import MuralKit
import Testing

@testable import Mural

/// A barra valida os itens a cada evento do mouse: uma validação sem mudança de estado não pode gravar nada no item, porque
/// cada gravação (uma imagem nova, a dica, a visibilidade) refaz o layout da barra inteira.
@Suite("Barra da janela: validar sem mudança não grava nada")
@MainActor
struct WindowToolbarValidationTests {
    @Test("Validar de novo, com o mesmo estado, mantém a mesma imagem do Favorito e o mesmo valor falado")
    func revalidatingKeepsTheFavoriteImage() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "WindowToolbarValidation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: BoardLibrary(rootDirectory: directory)))
        let bar = WindowToolbar(tabs: tabs, undoState: UndoState())
        let item = try #require(
            bar.toolbar(bar.toolbar, itemForItemIdentifier: .favorite, willBeInsertedIntoToolbar: false) as? ValidatedToolbarItem)
        let button = try #require(item.view as? NSButton)

        item.validate()
        let image = try #require(button.image)
        #expect(button.accessibilityValue() as? String == "Não", "sem mural na frente, nada é favorito")
        item.validate()
        #expect(button.image === image, "a validação trocou a imagem sem o estado mudar")
        #expect(button.toolTip == "Adicionar aos favoritos")
    }
}

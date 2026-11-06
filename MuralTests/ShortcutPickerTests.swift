import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Escolha de atalhos")
@MainActor
struct ShortcutPickerTests {
    @Test("Com permissão, o falso lista cinco atalhos em duas pastas")
    func listByFolder() async throws {
        let fake = FakeShortcutsLibrary()
        #expect(await fake.authorization() == .granted)
        let folders = ShortcutGrouping.folders(try await fake.shortcuts(), query: "")
        #expect(folders.map(\.name) == ["Compartilhar", "Rotina"])
        #expect(
            folders.map { $0.entries.map(\.name) } == [
                ["Converter imagens", "Enviar localização"], ["Água", "Modo foco", "Resumo do dia"],
            ])
    }

    @Test("A busca filtra pelo nome e pelo subtítulo")
    func searchFilters() {
        let all = FakeShortcutsLibrary.entries
        #expect(ShortcutGrouping.folders(all, query: "agua").flatMap(\.entries).map(\.id) == ["fake-3"])
        #expect(ShortcutGrouping.folders(all, query: "jpeg").flatMap(\.entries).map(\.id) == ["fake-5"])
    }

    @Test("Negado: nada é listado e pedir de novo não muda (a pessoa decide nos Ajustes)")
    func denied() async {
        let fake = FakeShortcutsLibrary(access: .denied)
        #expect(await fake.authorization() == .denied)
        #expect(await fake.requestAccess() == .denied)
        await #expect(throws: ShortcutsReadError.self) { try await fake.shortcuts() }
    }

    @Test("Não decidido: a lista só vem depois de pedir")
    func notDetermined() async throws {
        let fake = FakeShortcutsLibrary(access: .notDetermined)
        await #expect(throws: ShortcutsReadError.self) { try await fake.shortcuts() }
        #expect(await fake.requestAccess() == .granted)
        #expect(try await fake.shortcuts().count == 5)
    }

    @Test("Cada atalho marcado vira um cartão próprio")
    func cards() throws {
        let drafts = FakeShortcutsLibrary.entries.compactMap(\.draft)
        #expect(drafts.count == 5)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralShortcuts-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(items: []), store: BoardStore(directory: directory), persistence: .deferred)
        #expect(model.importAppLinks(drafts).count == 5)
        #expect(model.importAppLinks(drafts).isEmpty, "marcar de novo não duplica")
    }
}

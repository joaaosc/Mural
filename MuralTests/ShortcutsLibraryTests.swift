import AppKit
import CoreServices
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Biblioteca de atalhos")
@MainActor
struct ShortcutsLibraryTests {
    private func entry(_ id: String, _ name: String, folder: String?, subtitle: String? = nil) -> ShortcutEntry {
        ShortcutEntry(id: id, name: name, subtitle: subtitle, folderName: folder, colorHex: nil)
    }

    @Test("Os códigos do Apple Events viram os estados da permissão")
    func accessCodes() {
        #expect(ScriptingShortcutsLibrary.access(for: OSStatus(noErr)) == .granted)
        #expect(ScriptingShortcutsLibrary.access(for: OSStatus(errAEEventWouldRequireUserConsent)) == .notDetermined)
        #expect(ScriptingShortcutsLibrary.access(for: -1744) == .notDetermined)
        #expect(ScriptingShortcutsLibrary.access(for: -1743) == .denied)
        #expect(ScriptingShortcutsLibrary.access(for: OSStatus(procNotFound)) == .unavailable)
        #expect(ScriptingShortcutsLibrary.access(for: -1708) == .unavailable)
    }

    @Test("Pastas em ordem alfabética, sem pasta por último, atalhos por nome")
    func grouping() {
        let all = [
            entry("1", "Zebra", folder: "Rotina"), entry("2", "Solto", folder: nil), entry("3", "Água", folder: "Rotina"),
            entry("4", "Mapa", folder: "Compartilhar"),
        ]
        let folders = ShortcutGrouping.folders(all, query: "")
        #expect(folders.map(\.name) == ["Compartilhar", "Rotina", nil])
        #expect(folders.map { $0.entries.map(\.name) } == [["Mapa"], ["Água", "Zebra"], ["Solto"]])
    }

    @Test("A busca olha nome e subtítulo, sem diferenciar maiúsculas e acentos")
    func search() {
        let all = [entry("1", "Água", folder: nil), entry("2", "Foco", folder: nil, subtitle: "Silencia o Mac")]
        #expect(ShortcutGrouping.folders(all, query: "agua").flatMap(\.entries).map(\.id) == ["1"])
        #expect(ShortcutGrouping.folders(all, query: "SILENCIA").flatMap(\.entries).map(\.id) == ["2"])
        #expect(ShortcutGrouping.folders(all, query: "nada").isEmpty)
    }

    @Test("O cartão abre o atalho pelo nome codificado e guarda a pasta no subtítulo")
    func draft() throws {
        let draft = try #require(entry("1", "Mais & menos + 1", folder: "Rotina").draft)
        #expect(draft.app == .shortcuts)
        #expect(draft.url.absoluteString == "shortcuts://open-shortcut?name=Mais%20%26%20menos%20%2B%201")
        #expect(draft.title == "Mais & menos + 1")
        #expect(draft.subtitle == "Rotina")
        #expect(entry("2", "Solto", folder: nil).draft?.subtitle == nil)
    }

    @Test("Cor do atalho em #RRGGBB")
    func colorHex() {
        #expect(ScriptingShortcutsLibrary.hex(NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)) == "#FF8000")
        #expect(ScriptingShortcutsLibrary.hex("vermelho") == nil)
    }

    @Test("Cor do descritor typeRGBColor (3 × UInt16 na ordem nativa)")
    func colorHexFromDescriptor() throws {
        // Montado na ordem nativa, como o Apple Event Manager entrega.
        var data = Data()
        for channel: UInt16 in [0xFFFF, 0x8080, 0x0000] { withUnsafeBytes(of: channel) { data.append(contentsOf: $0) } }
        let descriptor = try #require(NSAppleEventDescriptor(descriptorType: DescType(typeRGBColor), data: data))
        #expect(ScriptingShortcutsLibrary.hex(descriptor) == "#FF8000")
        let text = NSAppleEventDescriptor(string: "x")
        #expect(ScriptingShortcutsLibrary.hex(text) == nil)
    }

    @Test("Montagem com colunas de tamanhos diferentes, pasta ausente e cor nula")
    func assembly() {
        let result = ScriptingShortcutsLibrary.entries(
            ids: ["a", "b", nil, "d"], names: ["Alfa", "Beta", "Sem id", ""], subtitles: ["Sub", ""], colors: ["texto"],
            folders: ["a": "Rotina"])
        #expect(result.map(\.id) == ["a", "b"])
        #expect(result[0].folderName == "Rotina")
        #expect(result[0].subtitle == "Sub")
        #expect(result[0].colorHex == nil)
        #expect(result[1].folderName == nil)
        #expect(result[1].subtitle == nil)
        // Menos nomes do que ids: o que não tem nome some em vez de estourar o índice.
        #expect(ScriptingShortcutsLibrary.entries(ids: ["a", "b"], names: ["Alfa"], subtitles: [], colors: [], folders: [:]).count == 1)
    }

    @Test("Indisponível: nada é listado")
    func unavailable() async {
        let fake = FakeShortcutsLibrary(access: .unavailable)
        #expect(await fake.authorization() == .unavailable)
        await #expect(throws: ShortcutsReadError.self) { try await fake.shortcuts() }
    }

    /// Spike do caminho real: abre o Shortcuts Events e pergunta a permissão SEM mostrar aviso. Precisa do app hospedeiro assinado com
    /// `scripting-targets`; só roda com `MURAL_AUTOMATION_SPIKE` (o aviso real do sistema exige a pessoa).
    @Test(
        "Spike: o Shortcuts Events abre e a permissão responde sem aviso",
        .enabled(if: ProcessInfo.processInfo.environment["MURAL_AUTOMATION_SPIKE"] != nil))
    func automationSpike() async throws {
        let library = ScriptingShortcutsLibrary()
        let opened = await library.openTargetIfNeeded()
        let state = await library.authorization(ask: false)
        print("MURAL_AUTOMATION_SPIKE opened=\(opened) state=\(state)")
        #expect(opened)
        #expect([.notDetermined, .granted].contains(state), "estado devolvido: \(state)")
        if state == .granted {
            let list = try await library.shortcuts()
            let folderNames = Set(list.compactMap(\.folderName))
            print("MURAL_AUTOMATION_SPIKE shortcuts=\(list.count) folders=\(folderNames.count)")
            #expect(!list.isEmpty)
            // Pastas só existem se a pessoa as criou: sem pastas, não há o que afirmar sobre elas.
            if !folderNames.isEmpty { #expect(list.contains { $0.folderName != nil }) }
            #expect(list.contains { $0.colorHex != nil })
        }
    }
}

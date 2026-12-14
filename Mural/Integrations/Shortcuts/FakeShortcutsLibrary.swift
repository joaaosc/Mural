#if DEBUG || MURAL_TEST_SUPPORT
/// Atalhos fixos para os testes: cinco atalhos em duas pastas, com a permissão escolhida no começo.
@MainActor
final class FakeShortcutsLibrary: ShortcutsProviding {
    private(set) var access: ShortcutsAccess

    init(access: ShortcutsAccess = .granted) {
        self.access = access
    }

    static let entries = [
        ShortcutEntry(id: "fake-1", name: "Resumo do dia", subtitle: "Agenda e tempo", folderName: "Rotina", colorHex: "#FF9500"),
        ShortcutEntry(id: "fake-2", name: "Modo foco", subtitle: nil, folderName: "Rotina", colorHex: "#5856D6"),
        ShortcutEntry(id: "fake-3", name: "Água", subtitle: "Lembrete de beber água", folderName: "Rotina", colorHex: "#32ADE6"),
        ShortcutEntry(id: "fake-4", name: "Enviar localização", subtitle: nil, folderName: "Compartilhar", colorHex: "#34C759"),
        ShortcutEntry(id: "fake-5", name: "Converter imagens", subtitle: "Para JPEG", folderName: "Compartilhar", colorHex: nil),
    ]

    func authorization() async -> ShortcutsAccess { access }

    func requestAccess() async -> ShortcutsAccess {
        if access == .notDetermined { access = .granted }
        return access
    }

    func shortcuts() async throws -> [ShortcutEntry] {
        guard access == .granted else { throw ShortcutsReadError() }
        return Self.entries
    }
}
#endif

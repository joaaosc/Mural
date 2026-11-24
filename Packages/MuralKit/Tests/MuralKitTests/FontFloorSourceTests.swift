import Foundation
import Testing

/// Lê os fontes das faces dos cartões e vigia a régua de letra: nada abaixo de 10 pt escrito com `.font(.system(size: N`.
/// As fichas de `CardType` só se comparam com elas mesmas; este teste pega um tamanho solto escrito direto na face.
@Suite("Régua de letra nos fontes das faces")
struct FontFloorSourceTests {
    /// Arquivo e tamanho que podem ficar abaixo de 10 pt, cada um com o porquê.
    private static let exceptions: Set<String> = [
        "Mural/Cards/ColorTagDot.swift:7",  // ícone de marca de cor, não é texto
        "Mural/Cards/ReminderCard.swift:7",  // marca de check dentro do círculo do lembrete, ícone
        "Mural/Cards/FolderPeekTile.swift:6",  // rótulo decorativo do leque da pasta, acessível pela pasta
    ]

    @Test("Nenhum .font(.system(size:)) abaixo de 10 pt nas faces, fora das exceções listadas")
    func noSmallSystemFontsOutsideTheExceptions() throws {
        // Este arquivo fica em <raiz>/Packages/MuralKit/Tests/MuralKitTests: cinco componentes acima está a raiz do repositório.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        var files: [URL] = []
        for folder in ["Mural/Cards", "Mural/Books", "Mural/Detail"] {
            let url = root.appendingPathComponent(folder)
            files += try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "swift" }
        }
        files.append(root.appendingPathComponent("Mural/Board/BoardFreeTextView.swift"))
        #expect(files.count > 10, "os fontes das faces precisam estar no disco")

        let pattern = try Regex(#"\.font\(\.system\(size:\s*([0-9]+(?:\.[0-9]+)?)"#)
        var found: Set<String> = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in text.matches(of: pattern) {
                guard let size = Double(String(match.output[1].substring ?? "")), size < 10 else { continue }
                let key = "\(file.path.replacingOccurrences(of: root.path + "/", with: "")):\(Int(size))"
                found.insert(key)
                #expect(Self.exceptions.contains(key), "letra de \(size) pt fora da lista de exceções: \(key)")
            }
        }
        #expect(found == Self.exceptions, "exceção que não existe mais deve sair da lista: \(Self.exceptions.subtracting(found))")
    }
}

import Foundation
import Testing

@testable import MuralKit

@Suite("Classificação de conteúdo")
struct ContentClassifierTests {
    @Test(
        "Extensões conhecidas viram o tipo certo",
        arguments: [
            ("foto.jpeg", ItemKind.image), ("foto.PNG", .image), ("foto.heic", .image),
            ("clip.mov", .video), ("clip.mp4", .video),
            ("gravacao.m4a", .audio), ("faixa.mp3", .audio), ("som.wav", .audio),
            ("doc.pdf", .pdf), ("nota.txt", .text), ("nota.md", .text), ("livro.epub", .book), ("LIVRO.EPUB", .book),
        ])
    func classifiesFiles(name: String, expected: ItemKind) {
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/\(name)")) == expected)
    }

    @Test("Extensão desconhecida e texto rico não são importados")
    func rejectsUnknown() {
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/x.xyz123")) == nil)
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/x.rtf")) == nil, "viraria nota com o código RTF")
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/x.html")) == nil)
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/x.zip")) == nil, "zip vira referência, não cartão")
    }

    @Test("A extensão de texto prevalece para arquivos curtos e Markdown com tarefas")
    func textFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let importer = ItemImporter(itemsDirectory: dir)
        for (name, text) in [("Oi.txt", "Oi"), ("Obra.md", "# Itens\n- [ ] Um\n- [x] Dois\n")] {
            let url = dir.appendingPathComponent(name)
            try text.write(to: url, atomically: true, encoding: .utf8)
            let item = try importer.importFile(at: url)
            #expect(item.kind == .text && item.text == text)
            #expect(item.title == url.deletingPathExtension().lastPathComponent)
        }
    }

    @Test("Título vem da primeira linha, sem marcadores e encurtado")
    func titles() {
        #expect(ContentClassifier.title(forText: "# Ideias\ncorpo") == "Ideias")
        #expect(ContentClassifier.title(forText: String(repeating: "a", count: 80)).hasSuffix("…"))
        #expect(ContentClassifier.title(forText: "   ") == "Nota")
    }
}

import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Cartão de referência a arquivo")
@MainActor
struct FileReferenceCardTests {
    private func file(missing: Bool = false) -> FileReferenceInfo {
        FileReferenceInfo(displayName: "a.zip", byteCount: 2_000_000, typeIdentifier: "public.zip-archive", isMissing: missing)
    }

    @Test("Valor falado com o arquivo presente")
    func spokenPresent() {
        let item = BoardItem(kind: .fileReference, title: "a.zip", fileReference: file())
        let text = CardAccessibilityValue.text(for: item)
        #expect(text.hasPrefix("Arquivo, "))
        #expect(!text.contains("não encontrado"))
        #expect(FileReferenceCard.missingMessage(for: file()) == nil)
    }

    @Test("Valor falado e faixa com o arquivo ausente")
    func spokenMissing() {
        let item = BoardItem(kind: .fileReference, title: "a.zip", fileReference: file(missing: true))
        #expect(CardAccessibilityValue.text(for: item).hasSuffix("não encontrado"))
        #expect(FileReferenceCard.missingMessage(for: file(missing: true)) == "Arquivo não encontrado")
    }

    @Test("Pasta mostra \"Pasta\" no lugar do tamanho")
    func folder() {
        let folder = FileReferenceInfo(displayName: "Fotos", isDirectory: true, isMissing: true)
        #expect(FileReferenceCard.sizeText(for: folder) == "Pasta")
        #expect(FileReferenceCard.missingMessage(for: folder) == "Pasta não encontrada")
    }

    @Test("Mídia ausente diz \"arquivo não encontrado\" no valor falado")
    func mediaMissingSpoken() {
        for kind in [ItemKind.image, .video, .pdf, .audio] {
            let item = BoardItem(kind: kind, title: "m")
            #expect(CardAccessibilityValue.text(for: item, isTargetMissing: true).contains("arquivo não encontrado"))
            #expect(!CardAccessibilityValue.text(for: item).contains("arquivo não encontrado"))
        }
    }

    @Test("Caminho abrevia a casa real e deixa o resto")
    func displayPath() {
        #expect(FileReferenceCard.displayPath("/Users/ana/Docs/a.txt", home: "/Users/ana") == "~/Docs/a.txt")
        #expect(FileReferenceCard.displayPath("/Users/ana", home: "/Users/ana") == "~")
        #expect(FileReferenceCard.displayPath("/Users/anabela/a.txt", home: "/Users/ana") == "/Users/anabela/a.txt")
        #expect(FileReferenceCard.displayPath("/Volumes/X/a.txt", home: "/Users/ana") == "/Volumes/X/a.txt")
    }

    @Test("Áudio fala a duração quando ela é conhecida")
    func audioValue() {
        let item = BoardItem(kind: .audio, title: "voz.m4a")
        #expect(CardAccessibilityValue.text(for: item) == "Áudio")
        #expect(CardAccessibilityValue.text(for: item, audioDuration: 72) == "Áudio, \(NowPlayingTime.spoken(72))")
    }
}

import Foundation
import Testing

@testable import Mural

/// A profundidade de abrir uma pasta (`FolderDepth`): quando o mural recua e o conteúdo entra com escala, e o quanto.
@Suite("Profundidade ao abrir pasta")
@MainActor
struct FolderDepthTests {
    private let folder = Destination.collection(UUID())

    @Test("Só uma pasta pede a profundidade: sem nada aberto e na página de um cartão, tudo fica como está")
    func onlyFoldersAsk() {
        #expect(FolderDepth.applies(to: folder, level: .full, reduceMotion: false))
        #expect(FolderDepth.applies(to: folder, level: .subtle, reduceMotion: false))
        #expect(!FolderDepth.applies(to: nil, level: .full, reduceMotion: false))
        #expect(!FolderDepth.applies(to: .item(UUID()), level: .full, reduceMotion: false))
    }

    @Test("Com os efeitos desligados ou com Reduzir Movimento, nada recua nem muda de escala")
    func respectsTheSettings() {
        #expect(!FolderDepth.applies(to: folder, level: .off, reduceMotion: false))
        for level in VisualEffectsLevel.allCases {
            #expect(!FolderDepth.applies(to: folder, level: level, reduceMotion: true))
        }
    }

    @Test("O recuo é discreto: poucos por cento de escala, o mural continua à vista e o conteúdo quase não muda de tamanho")
    func staysDiscreet() {
        #expect((0.95..<1).contains(FolderDepth.recededScale))
        #expect((0.7..<1).contains(FolderDepth.recededOpacity))
        #expect((FolderDepth.recededScale..<1).contains(FolderDepth.contentEntryScale))
    }
}

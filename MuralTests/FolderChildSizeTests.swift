import CoreGraphics
import Testing

@testable import Mural
@testable import MuralKit

/// O passo de tamanho (Grande, Extra) vale só para cartão solto na raiz: dentro da pasta o arranjo é da grade e da prévia.
@Suite("Tamanho de cartão dentro de pasta")
@MainActor
struct FolderChildSizeTests {
    @Test("A prévia da pasta usa o tamanho padrão do filho, mesmo com Grande gravado")
    func peekIgnoresSizeStep() {
        let folder = BoardItem(kind: .folder, title: "Pasta")
        var plain = BoardItem(kind: .text, title: "a", parentID: folder.id)
        var large = BoardItem(kind: .text, title: "b", parentID: folder.id)
        large.size = BoardLayout.size(of: .extraLarge, for: large)
        plain.size = nil
        let content = FolderPeekContent.make(
            folderID: folder.id, folder: CGRect(x: 0, y: 0, width: 120, height: 160), children: [plain, large],
            visible: CGRect(x: -2_000, y: -2_000, width: 6_000, height: 6_000), obstacles: [])
        let standard = BoardLayout.cardSize(for: large)
        for entry in content.entries {
            #expect(entry.tile.frame.width == standard.width * FolderPeekLayout.tileScale)
            #expect(entry.tile.frame.height == standard.height * FolderPeekLayout.tileScale)
        }
        #expect(content.entries.count == 2)
    }
}

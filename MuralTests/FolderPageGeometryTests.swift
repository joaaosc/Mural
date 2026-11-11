import CoreGraphics
import Foundation
import Testing

@testable import Mural

struct FolderPageGeometryTests {
    private func columns(_ count: Int) -> [FolderPageColumnItem] {
        (0..<count).map { index in
            FolderPageColumnItem(
                id: UUID(), lane: index % 3 == 0 ? .notes : .media, aspectRatio: [0.75, 1, 1.6, 0.5][index % 4])
        }
    }

    private func stickies(_ count: Int) -> [FolderPageSticky] {
        (0..<count).map { FolderPageSticky(id: UUID(), position: CGPoint(x: Double($0 % 5) * 30 - 60, y: Double($0) * 200)) }
    }

    @Test("O arranjo dos dados bate com o da grade de antes (altura = largura ÷ proporção) e com o dos post-its")
    func matchesTheStoredArrangement() {
        for width: CGFloat in [320, 840, 1_400] {
            let items = columns(40)
            let sticky = stickies(6)
            let geometry = FolderPageGeometry(width: width, columns: items, stickies: sticky)
            let expected = GalleryArrangement(
                width: width, lanes: items.map(\.lane)
            ) { index, columnWidth in columnWidth / items[index].aspectRatio }
            #expect(geometry.columnFrames == expected.frames)
            #expect(geometry.columnsHeight == expected.size.height)
            #expect(geometry.stickyFrames == sticky.map { StickyPlacement.frame(for: $0.position, width: width) })
            #expect(geometry.size.height == max(expected.size.height, geometry.stickiesHeight))
            #expect(geometry.size.width == width)
        }
    }

    @Test("Só mídia, só notas e pasta vazia")
    func singleLanesAndEmpty() {
        let media = (0..<5).map { _ in FolderPageColumnItem(id: UUID(), lane: .media, aspectRatio: 1) }
        let expected = GalleryArrangement(width: 900, lanes: Array(repeating: .media, count: 5)) { _, columnWidth in columnWidth }
        #expect(FolderPageGeometry(width: 900, columns: media, stickies: []).columnFrames == expected.frames)
        #expect(FolderPageGeometry(width: 900, columns: [], stickies: []).size.height == 0)
    }

    @Test("Os quadros no espaço do conteúdo somam o recuo da página")
    func contentFramesIncludeThePadding() {
        let items = columns(6)
        let geometry = FolderPageGeometry(width: 800, columns: items, stickies: [])
        for (item, frame) in zip(items, geometry.columnFrames) {
            #expect(
                geometry.contentFrameByID[item.id]
                    == frame.offsetBy(dx: FolderPageGeometry.contentOrigin.x, dy: FolderPageGeometry.contentOrigin.y))
        }
    }

    @Test("A faixa visível devolve só as células que a cruzam")
    func indicesIntersectingARange() {
        let items = columns(200)
        let geometry = FolderPageGeometry(width: 900, columns: items, stickies: [])
        let origin = FolderPageGeometry.contentOrigin.y
        let range = (origin + 1_000)...(origin + 1_600)
        let found = Set(geometry.columnIndices(in: range))
        let band = CGRect(x: -10_000, y: 1_000, width: 30_000, height: 600)
        let expected = Set(geometry.columnFrames.indices.filter { geometry.columnFrames[$0].intersects(band) })
        #expect(!found.isEmpty)
        #expect(found.count < items.count)
        // Quem encosta exatamente na borda também entra (a folga cobre o arredondamento); nunca falta quem cruza.
        #expect(expected.isSubset(of: found))
        for index in found {
            #expect(geometry.columnFrames[index].maxY >= 1_000 && geometry.columnFrames[index].minY <= 1_600)
        }
    }

    @MainActor
    @Test("O cache não refaz o arranjo com as mesmas entradas e refaz uma vez ao mudar a largura ou o mural")
    func cacheRebuildsOnlyWhenInputsChange() {
        let cache = FolderPageGeometryCache()
        let folder = UUID()
        let items = columns(30)
        var makeCalls = 0
        func ask(revision: UInt64, width: CGFloat) -> FolderPageGeometry {
            cache.geometry(folderID: folder, revision: revision, width: width) {
                makeCalls += 1
                return (items, [])
            }
        }
        let first = ask(revision: 1, width: 800)
        for _ in 0..<5 { _ = ask(revision: 1, width: 800) }
        #expect(cache.buildCount == 1)
        #expect(makeCalls == 1)
        #expect(ask(revision: 1, width: 800).columnFrames == first.columnFrames)

        _ = ask(revision: 1, width: 900)
        #expect(cache.buildCount == 2)
        for _ in 0..<3 { _ = ask(revision: 1, width: 900) }
        #expect(cache.buildCount == 2)

        _ = ask(revision: 2, width: 900)
        #expect(cache.buildCount == 3)
        #expect(cache.latest?.width == 900)
    }
}

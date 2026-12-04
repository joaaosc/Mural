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

    @Test("A faixa montada cobre a área visível mais uma tela inteira para cada lado")
    func bandMarginIsAtLeastOneScreen() {
        let container: CGFloat = 800
        for minY: CGFloat in [-60, 0, 137, 5_000.5, 12_345] {
            let visible = CGRect(x: 0, y: minY, width: 900, height: container)
            let band = FolderVisibleBand(visibleRect: visible, containerHeight: container)
            #expect(band.mountedRange.lowerBound <= visible.minY - container)
            #expect(band.mountedRange.upperBound >= visible.maxY + container)
            // E não monta muito além disso: no máximo duas telas e meia para cada lado.
            #expect(band.mountedRange.lowerBound >= visible.minY - container * 2.5)
            #expect(band.mountedRange.upperBound <= visible.maxY + container * 2.5)
        }
    }

    @Test("A faixa só muda de degrau: rolar um pouco dentro dele não refaz a página")
    func bandChangesOnlyByStep() {
        let container: CGFloat = 800
        func band(_ minY: CGFloat) -> FolderVisibleBand {
            FolderVisibleBand(visibleRect: CGRect(x: 0, y: minY, width: 900, height: container), containerHeight: container)
        }
        #expect(band(1_000) == band(1_010))
        #expect(band(1_000) == band(1_199))
        #expect(band(1_000) != band(1_700))
        // Valores inválidos da rolagem não derrubam nada.
        _ = FolderVisibleBand(visibleRect: CGRect(x: 0, y: CGFloat.infinity, width: 1, height: 1), containerHeight: CGFloat.nan)
    }

    @Test("Posição de rolagem gigante (valor vindo de fora) prende o degrau em vez de estourar o Int")
    func bandClampsHugeOffsets() {
        for minY: CGFloat in [1e300, -1e300, CGFloat.greatestFiniteMagnitude, -CGFloat.greatestFiniteMagnitude] {
            let band = FolderVisibleBand(visibleRect: CGRect(x: 0, y: minY, width: 900, height: 800), containerHeight: 800)
            #expect(band.last >= band.first)
            #expect(band.mountedRange.lowerBound.isFinite && band.mountedRange.upperBound.isFinite)
        }
    }

    @Test("Dada a área visível, as células montadas são as que cruzam a faixa; as do fim da pasta ficam de fora")
    func mountedCellsAreTheOnesCrossingTheBand() {
        let items = columns(500)
        let geometry = FolderPageGeometry(width: 1_000, columns: items, stickies: [])
        let container: CGFloat = 800
        let visible = CGRect(x: 0, y: 4_000, width: 1_000, height: container)
        let band = FolderVisibleBand(visibleRect: visible, containerHeight: container)
        let found = Set(geometry.columnIndices(in: band.mountedRange))
        let origin = FolderPageGeometry.contentOrigin.y
        let mustHave = Set(
            geometry.columnFrames.indices.filter {
                let frame = geometry.columnFrames[$0].offsetBy(dx: 0, dy: origin)
                return frame.maxY >= visible.minY - container && frame.minY <= visible.maxY + container
            })
        #expect(!mustHave.isEmpty)
        #expect(mustHave.isSubset(of: found), "toda célula na área visível ou a uma tela dela está montada")
        #expect(found.count < items.count / 2, "a maior parte da pasta fica fora da árvore: \(found.count) de \(items.count)")
        #expect(!found.contains(items.count - 1) && !found.contains(0))
    }
}

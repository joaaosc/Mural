import Foundation
import Testing

@testable import MuralKit

@Suite("Fixtures estruturais de performance")
struct PerformanceBoardFixtureTests {
    @Test("A mesma configuração gera o mesmo mural")
    func isReproducible() {
        let first = PerformanceBoardFixture.make(size: .items500, mediaDensity: .percent50)
        let second = PerformanceBoardFixture.make(size: .items500, mediaDensity: .percent50)

        #expect(first == second)
        #expect(first.items.map(\.id) == second.items.map(\.id))
        #expect(first.items.map(\.createdAt) == second.items.map(\.createdAt))
        #expect(first.items.map(\.position) == second.items.map(\.position))
    }

    @Test("Os perfis têm a contagem e a densidade exatas")
    func hasExpectedCountAndMediaDensity() {
        for size in PerformanceFixtureSize.allCases {
            for density in PerformanceFixtureMediaDensity.allCases {
                let board = PerformanceBoardFixture.make(size: size, mediaDensity: density)
                let mediaCount = board.items.filter { $0.kind.storesFile }.count

                #expect(board.items.count == size.rawValue)
                #expect(mediaCount == size.rawValue * density.rawValue / 100)
            }
        }
    }

    @Test("A fixture contém todos os tipos e os dois estados de prévia")
    func containsRepresentativeKindsAndPreviews() {
        let board = PerformanceBoardFixture.make(size: .items100, mediaDensity: .percent10)
        let kinds = Set(board.items.map(\.kind.rawValue))

        // O contato e os cartões das versões 18, 19, 24 e 25 (áudio, arquivo, cartão de app, livro, tabela, função) ainda não fazem parte da
        // fixture de desempenho: os índices obrigatórios e a distribuição são fixos (as medições antigas continuam comparáveis), e os
        // dessas versões subiriam o mural para ela.
        for kind in ItemKind.allCases where ![.contact, .audio, .fileReference, .appLink, .book, .table, .plot].contains(kind) {
            #expect(kinds.contains(kind.rawValue), "faltou o tipo \(kind.rawValue)")
        }

        let links = board.items.compactMap(\.link)
        let expectedPreviewDate = Date(timeIntervalSince1970: 1_735_689_606.5)
        #expect(
            links.contains {
                $0.previewImageFile != nil && $0.preview == .ready(fetchedAt: expectedPreviewDate)
            }
        )
        #expect(links.contains { $0.previewImageFile == nil && $0.preview == .pending })

        let media = board.items.filter { $0.kind.storesFile }
        #expect(media.allSatisfy { $0.fileName?.hasPrefix("structural-fixture-") == true })
    }

    @Test("As posições dos cartões são determinísticas e distribuídas")
    func distributesPositions() {
        let board = PerformanceBoardFixture.make(size: .items2000, mediaDensity: .percent50)
        let root = board.rootItems
        let positions = Set(root.map(\.position))
        let xs = root.map(\.position.x)
        let ys = root.map(\.position.y)

        #expect(root.count > 100)
        #expect(positions.count == root.count)
        #expect((xs.max() ?? 0) > (xs.min() ?? 0))
        #expect((ys.max() ?? 0) > (ys.min() ?? 0))
    }

    @Test("Sem traços pedidos, o mural é o de antes; com traços, a tinta é reprodutível, espalhada e já normalizada")
    func strokesOptionIsReproducible() throws {
        let plain = PerformanceBoardFixture.make(size: .items100, mediaDensity: .percent10)
        #expect(plain.ink.isEmpty)
        #expect(plain == PerformanceBoardFixture.make(size: .items100, mediaDensity: .percent10, strokes: 0))
        #expect(plain.formatVersion < 15, "sem tinta, a versão do formato não sobe")

        let inked = PerformanceBoardFixture.make(size: .items500, mediaDensity: .percent50, strokes: 500)
        #expect(inked == PerformanceBoardFixture.make(size: .items500, mediaDensity: .percent50, strokes: 500))
        #expect(inked.items == PerformanceBoardFixture.make(size: .items500, mediaDensity: .percent50).items)
        #expect(inked.ink.count == 500)
        #expect(Set(inked.ink.map(\.id)).count == 500)
        #expect(Set(inked.ink.map(\.id)).isDisjoint(with: inked.items.map(\.id)))
        #expect(inked.ink.allSatisfy { $0.points.count == PerformanceBoardFixture.pointsPerStroke })
        #expect(inked.ink.allSatisfy { $0 == $0.normalized() }, "cada traço já está como o mural guarda")
        #expect(Set(inked.ink.map(\.tool)) == Set(InkTool.allCases))
        #expect(inked.formatVersion == 15)

        let bounds = try #require(InkGeometry.boundingRect(of: inked.ink))
        #expect(bounds.width > 3_000 && bounds.height > 1_000, "os traços cobrem a área dos cartões")
    }

    @Test("500 traços vão e voltam pelo JSON do mural num tempo folgado (informativo)")
    func fiveHundredStrokesEncodeAndDecode() throws {
        let board = PerformanceBoardFixture.make(size: .items500, mediaDensity: .percent50, strokes: 500)
        // O mesmo formato do `board.json` do repositório: chaves em ordem e datas em segundos.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.timeIntervalSinceReferenceDate)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            Date(timeIntervalSinceReferenceDate: try decoder.singleValueContainer().decode(Double.self))
        }
        let clock = ContinuousClock()
        var data = Data()
        let encoding = try clock.measure { data = try encoder.encode(board) }
        var decoded = Board()
        let decoding = try clock.measure { decoded = try decoder.decode(Board.self, from: data) }
        let inkBytes = try encoder.encode(board.ink).count

        #expect(decoded == board)
        // Limites folgados: o teste só avisa de uma piora grande; os números de verdade são da medição no app.
        #expect(data.count < 8 * 1_024 * 1_024)
        #expect(encoding < .seconds(10))
        #expect(decoding < .seconds(10))
        print("tinta: 500 traços, \(inkBytes) de \(data.count) bytes do mural; codificar \(encoding), decodificar \(decoding)")
    }

    @Test("A hierarquia não tem ciclos e respeita o limite de profundidade")
    func hierarchyIsValid() {
        let board = PerformanceBoardFixture.make(size: .items2000, mediaDensity: .percent90)
        let byID = Dictionary(uniqueKeysWithValues: board.items.map { ($0.id, $0) })

        for item in board.items {
            if let parentID = item.parentID {
                #expect(byID[parentID]?.kind == .folder, "pai inválido para \(item.title)")
            }

            var visited: Set<UUID> = [item.id]
            var current = item.parentID
            var depth = 0
            while let parentID = current {
                guard visited.insert(parentID).inserted, let parent = byID[parentID] else {
                    #expect(Bool(false), "ciclo ou pai ausente em \(item.title)")
                    break
                }
                #expect(parent.kind == .folder)
                depth += 1
                #expect(depth <= Board.maximumFolderDepth)
                current = parent.parentID
            }
        }

        let folders = board.items.filter { $0.kind == .folder }
        #expect(folders.contains { board.depth(of: $0.id) == 0 })
        #expect(folders.contains { board.depth(of: $0.id) >= 2 })
    }
}

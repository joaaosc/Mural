import Foundation
import Testing

@testable import MuralKit

@Suite("Tamanhos do cartão de evento do Calendário")
struct CalendarCardSizeTests {
    private static let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private static func calendarItem(x: Double = 500, y: Double = 500, size: BoardSize? = nil, hasEvent: Bool = true) -> BoardItem {
        let event = EventInfo(identifier: "EV", start: date, end: date.addingTimeInterval(3_600))
        return BoardItem(
            kind: .appLink, title: "Reunião", createdAt: date, position: BoardPoint(x: x, y: y),
            appLink: AppLinkSnapshot(
                app: .calendar, url: URL(string: "ical://ekevent/EV")!, title: "Reunião", event: hasEvent ? event : nil),
            size: size)
    }

    @Test("O evento aceita o tamanho grande e o mostra; voltar ao médio, o padrão, não grava tamanho")
    func resizeToPresets() throws {
        var board = Board(items: [Self.calendarItem()])
        let id = try #require(board.items.first?.id)

        let grew = board.resize(id: id, to: BoardSize(width: 240, height: 240))
        #expect(grew)
        let large = try #require(board.items.first)
        #expect(BoardLayout.size(of: large).width == 240 && BoardLayout.size(of: large).height == 240)
        #expect(large.size == BoardSize(width: 240, height: 240))
        #expect(board.formatVersion == 18)

        let backToMedium = board.resize(id: id, to: BoardSize(width: 240, height: 120))
        #expect(backToMedium)
        #expect(board.items.first?.size == nil)
    }

    @Test("Um tamanho qualquer encaixa no pronto mais parecido; o médio não é gravado")
    func normalizesToTheNearestPreset() {
        let item = Self.calendarItem()
        #expect(BoardLayout.normalizedSize(BoardSize(width: 240, height: 120), for: item) == nil)
        #expect(BoardLayout.normalizedSize(BoardSize(width: 130, height: 110), for: item) == BoardSize(width: 120, height: 120))
        #expect(BoardLayout.normalizedSize(BoardSize(width: 250, height: 250), for: item) == BoardSize(width: 240, height: 240))
        #expect(BoardLayout.normalizedSize(BoardSize(width: .nan, height: 0), for: item) == nil)
        // Guardado fora da lista (mural editado por fora): aparece no mais parecido.
        let odd = BoardLayout.size(of: Self.calendarItem(size: BoardSize(width: 200, height: 200)))
        #expect(odd.width == 240 && odd.height == 240)
    }

    @Test("Arrastar um canto escolhe o tamanho pronto mais parecido, com o canto oposto parado e a origem nunca negativa")
    func cornerDragSnapsToPresets() {
        let growDown = BoardLayout.resizedFrame(of: Self.calendarItem(), corner: .bottomTrailing, deltaWidth: 0, deltaHeight: 120)
        #expect(growDown.size == BoardSize(width: 240, height: 240) && growDown.origin == BoardPoint(x: 500, y: 500))
        #expect(growDown.proportion == nil)

        let shrinkFromLeft = BoardLayout.resizedFrame(of: Self.calendarItem(), corner: .topLeading, deltaWidth: 120, deltaHeight: 0)
        #expect(shrinkFromLeft.size == BoardSize(width: 120, height: 120) && shrinkFromLeft.origin == BoardPoint(x: 620, y: 500))

        // No começo do mural, crescer para cima levaria a origem a y < 0: o grande fica de fora e o cartão continua médio.
        let atStart = BoardLayout.resizedFrame(
            of: Self.calendarItem(x: 0, y: 0), corner: .topLeading, deltaWidth: -120, deltaHeight: -120)
        #expect(atStart.size == BoardSize(width: 240, height: 120) && atStart.origin == BoardPoint(x: 0, y: 0))
    }

    @Test("Durante o arrasto o tamanho mostrado só troca com folga: o ponteiro na metade do caminho não fica trocando")
    func hysteresisKeepsTheShownSize() {
        let item = Self.calendarItem()
        let nearMiddle = BoardLayout.resizedFrame(of: item, corner: .bottomTrailing, deltaWidth: 0, deltaHeight: 55)
        #expect(nearMiddle.size == BoardSize(width: 240, height: 240))
        let kept = BoardLayout.resizedFrame(
            of: item, corner: .bottomTrailing, deltaWidth: 0, deltaHeight: 55, keepingCalendarSize: .medium)
        #expect(kept.size == BoardSize(width: 240, height: 120))
        let clear = BoardLayout.resizedFrame(
            of: item, corner: .bottomTrailing, deltaWidth: 0, deltaHeight: 80, keepingCalendarSize: .medium)
        #expect(clear.size == BoardSize(width: 240, height: 240))
    }

    @Test("Nos outros dois cantos o canto oposto também fica parado")
    func otherCorners() {
        let shrinkFromRight = BoardLayout.resizedFrame(
            of: Self.calendarItem(), corner: .topTrailing, deltaWidth: -120, deltaHeight: 0)
        #expect(shrinkFromRight.size == BoardSize(width: 120, height: 120) && shrinkFromRight.origin == BoardPoint(x: 500, y: 500))
        let growDownLeft = BoardLayout.resizedFrame(
            of: Self.calendarItem(), corner: .bottomLeading, deltaWidth: 0, deltaHeight: 120)
        #expect(growDownLeft.size == BoardSize(width: 240, height: 240) && growDownLeft.origin == BoardPoint(x: 500, y: 500))
    }

    @Test("Quadro novo pelo canto de cima grava posição e tamanho; voltar ao médio não grava tamanho; dentro de pasta, só o tamanho")
    func setFrameRules() throws {
        var board = Board(items: [Self.calendarItem()])
        let id = try #require(board.items.first?.id)
        let moved = board.setFrame(id: id, origin: BoardPoint(x: 620, y: 500), size: BoardSize(width: 120, height: 120))
        #expect(moved)
        #expect(board.items.first?.position == BoardPoint(x: 620, y: 500))
        #expect(board.items.first?.size == BoardSize(width: 120, height: 120))
        let back = board.setFrame(id: id, origin: BoardPoint(x: 500, y: 500), size: BoardSize(width: 240, height: 120))
        #expect(back)
        #expect(board.items.first?.size == nil)

        var child = Self.calendarItem()
        child.parentID = UUID()
        var nested = Board(items: [child])
        let framed = nested.setFrame(id: child.id, origin: .zero, size: BoardSize(width: 240, height: 240))
        #expect(!framed)
        let resized = nested.resize(id: child.id, to: BoardSize(width: 240, height: 240))
        #expect(resized)
    }

    @Test("Só o evento do Calendário muda de tamanho entre os cartões de app; a regra por tipo continua falsa")
    func onlyCalendarEventsAreResizable() {
        #expect(BoardLayout.isResizable(Self.calendarItem()))
        #expect(!BoardLayout.isResizable(Self.calendarItem(hasEvent: false)))
        #expect(!BoardLayout.isResizable(.appLink))
        let maps = BoardItem(
            kind: .appLink, title: "Lugar",
            appLink: AppLinkSnapshot(
                app: .maps, url: URL(string: "https://maps.apple.com/place?coordinate=1,2&name=Lugar")!, title: "Lugar",
                place: PlaceInfo(latitude: 1, longitude: 2, name: "Lugar")))
        #expect(!BoardLayout.isResizable(maps))
        var board = Board(items: [maps])
        let resized = board.resize(id: maps.id, to: BoardSize(width: 240, height: 240))
        #expect(!resized)
    }

    @Test("O tamanho escolhido sobrevive à gravação e à leitura, sem subir o formato")
    func sizeSurvivesRoundTrip() throws {
        let board = Board(items: [Self.calendarItem(size: BoardSize(width: 120, height: 120))])
        let decoded = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
        #expect(decoded.items.first?.size == BoardSize(width: 120, height: 120))
        #expect(decoded.formatVersion == 18)
        let item = try #require(decoded.items.first)
        #expect(BoardLayout.calendarCardSize(of: item) == .small)
    }
}

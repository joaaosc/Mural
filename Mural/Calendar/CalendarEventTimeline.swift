import Foundation

/// A janela de horas do cartão grande do evento: de uma hora cheia antes do início até uma depois do fim, em no máximo
/// `maximumRows` linhas de uma hora. Um evento mais longo é cortado no fim da janela (`continues`). Pura, com o fuso explícito,
/// para testar sem depender do Mac.
struct CalendarEventTimeline: Equatable {
    /// O teto de linhas (horas): o cartão tem 240 pt e a linha do tempo divide uns 150 entre elas.
    static let maximumRows = 6
    static let minimumRows = 3
    private static let hour: TimeInterval = 3_600

    /// O começo da janela: uma hora cheia do fuso pedido, uma hora antes do início do evento.
    let start: Date
    /// Quantas linhas de uma hora a janela tem, de `minimumRows` a `maximumRows`.
    let rows: Int
    /// Onde o evento começa e termina, em linhas contadas do topo da janela; o fim nunca passa de `rows`.
    let eventStartRow: Double
    let eventEndRow: Double
    /// Se o evento segue depois do fim da janela.
    let continues: Bool

    init(start eventStart: Date, end eventEnd: Date, timeZone: TimeZone) {
        // O fim nunca antes do início (evento sem duração). A hora cheia é a do fuso: com meia hora de diferença para o UTC
        // (Índia), ela não cai na do UTC, por isso a conta soma o deslocamento antes de arredondar.
        let end = max(eventEnd, eventStart)
        let offset = Double(timeZone.secondsFromGMT(for: eventStart))
        let firstLocal = ((eventStart.timeIntervalSinceReferenceDate + offset) / Self.hour).rounded(.down) * Self.hour - Self.hour
        let lastLocal = ((end.timeIntervalSinceReferenceDate + offset) / Self.hour).rounded(.up) * Self.hour + Self.hour
        let wanted = ((lastLocal - firstLocal) / Self.hour).rounded()
        let rowCount = wanted.isFinite ? Int(min(max(wanted, Double(Self.minimumRows)), Double(Self.maximumRows))) : Self.minimumRows
        let windowStart = Date(timeIntervalSinceReferenceDate: firstLocal - offset)
        let endRow = end.timeIntervalSince(windowStart) / Self.hour
        start = windowStart
        rows = rowCount
        eventStartRow = eventStart.timeIntervalSince(windowStart) / Self.hour
        eventEndRow = min(endRow, Double(rowCount))
        continues = endRow > Double(rowCount)
    }

    /// As horas cheias que a janela marca, de cima para baixo: uma a mais que as linhas, para fechar a última.
    var lineDates: [Date] {
        (0...rows).map { start.addingTimeInterval(Double($0) * Self.hour) }
    }
}

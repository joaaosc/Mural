import Foundation

/// Os tamanhos em que o cartão de evento do Calendário encaixa, como os de um widget: pequeno (um cartão), médio (dois cartões de
/// largura, o padrão de sempre) e grande (dois por dois). O canto do cartão só para neles; os nomes mostrados na tela ficam no app.
public enum CalendarCardSize: CaseIterable, Sendable {
    case small, medium, large

    public var size: BoardSize {
        switch self {
        case .small: BoardSize(width: 120, height: 120)
        case .medium: BoardSize(width: 240, height: 120)
        case .large: BoardSize(width: 240, height: 240)
        }
    }

    /// Quanto um tamanho precisa ficar mais perto que o de agora para o arrasto trocar (na medida de `nearest`, cerca de 15 %): sem
    /// essa folga, o ponteiro parado na metade do caminho trocaria de tamanho, com toque e brilho, a cada tremida.
    public static let switchMargin = 0.15

    /// O tamanho pronto mais parecido com `size`, entre `candidates`: a diferença de cada lado é medida em proporção (logaritmo),
    /// para crescer de 120 para 240 pesar o mesmo que encolher de 240 para 120. Com `current` (o tamanho que o arrasto mostra agora),
    /// ele só é trocado por um que fique `switchMargin` mais perto. Um tamanho inválido (zero, negativo, NaN) dá o médio.
    public static func nearest(
        to size: BoardSize, among candidates: [CalendarCardSize] = allCases, keeping current: CalendarCardSize? = nil
    ) -> CalendarCardSize {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return .medium }
        let best = candidates.min { distance($0.size, size) < distance($1.size, size) } ?? .medium
        guard let current, current != best, candidates.contains(current) else { return best }
        return distance(current.size, size) - distance(best.size, size) < switchMargin ? current : best
    }

    private static func distance(_ lhs: BoardSize, _ rhs: BoardSize) -> Double {
        abs(log(lhs.width / rhs.width)) + abs(log(lhs.height / rhs.height))
    }
}

extension BoardLayout {
    /// Se o cartão é um evento do Calendário (o link sem evento não muda de tamanho).
    public static func isCalendarEventCard(_ item: BoardItem) -> Bool {
        item.kind == .appLink && item.appLink?.app == .calendar && item.appLink?.event != nil
    }

    /// O tamanho pronto de um cartão de evento: o guardado, encaixado no mais parecido (mural editado por fora ou de outra versão), ou
    /// o médio sem tamanho guardado. `nil` nos outros cartões.
    public static func calendarCardSize(of item: BoardItem) -> CalendarCardSize? {
        guard isCalendarEventCard(item) else { return nil }
        return item.size.map { CalendarCardSize.nearest(to: $0) } ?? .medium
    }

    /// Se a pessoa pode mudar o tamanho deste cartão: os tipos de `isResizable(_:)` e o evento do Calendário, que encaixa nos tamanhos
    /// prontos. A versão por tipo continua falsa para cartões de app: só o evento muda de tamanho.
    public static func isResizable(_ item: BoardItem) -> Bool {
        isResizable(item.kind) || isCalendarEventCard(item)
    }

    /// `normalizedSize(_:for:)` de um cartão. No evento do Calendário vale o tamanho pronto mais parecido, e `nil` no médio, o padrão:
    /// voltar a ele não deixa tamanho gravado.
    public static func normalizedSize(_ size: BoardSize?, for item: BoardItem) -> BoardSize? {
        if supportsSizeSteps(item) {
            guard let size, let step = CardSizeStep.allCases.first(where: { Self.size(of: $0, for: item) == size }) else { return nil }
            return step == .normal ? nil : size
        }
        guard isCalendarEventCard(item) else { return normalizedSize(size, for: item.kind, standard: cardSize(for: item)) }
        guard let size else { return nil }
        let preset = CalendarCardSize.nearest(to: size)
        return preset == .medium ? nil : preset.size
    }

    /// O quadro de um cartão de evento depois de a pessoa arrastar um canto: o tamanho pronto mais parecido com o que o ponteiro pede,
    /// com o canto oposto parado. Um tamanho que levaria a origem para antes do começo do mural fica de fora (o canto oposto andaria).
    /// `keeping` é o tamanho que o arrasto já mostra, que só troca com folga (`CalendarCardSize.switchMargin`).
    static func resizedCalendarFrame(
        of item: BoardItem, corner: ResizeCorner, deltaWidth: Double, deltaHeight: Double, keeping: CalendarCardSize? = nil
    ) -> (origin: BoardPoint, size: BoardSize) {
        let current = calendarCardSize(of: item) ?? .medium
        let start = current.size
        let wanted = BoardSize(
            width: max(start.width + (corner.isLeading ? -deltaWidth : deltaWidth), 1),
            height: max(start.height + (corner.isTop ? -deltaHeight : deltaHeight), 1))
        let fitting = CalendarCardSize.allCases.filter { preset in
            (!corner.isLeading || item.position.x + start.width - preset.size.width >= minimumCoordinate)
                && (!corner.isTop || item.position.y + start.height - preset.size.height >= minimumCoordinate)
        }
        let chosen = CalendarCardSize.nearest(to: wanted, among: fitting.isEmpty ? [current] : fitting, keeping: keeping).size
        let origin = BoardPoint(
            x: corner.isLeading ? item.position.x + start.width - chosen.width : item.position.x,
            y: corner.isTop ? item.position.y + start.height - chosen.height : item.position.y)
        return (origin, chosen)
    }
}

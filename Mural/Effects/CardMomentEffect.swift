import MuralKit
import SwiftUI

/// Os momentos curtos dos cartões de um mural: chegar (criado, colado, solto ou devolvido pelo desfazer), receber um cartão (pasta),
/// encaixar num tamanho e se desfazer (sumir encolhendo um pouco) ao ser apagado. Cada cartão guarda só o último; um novo substitui o anterior e toca de novo.
@MainActor
@Observable
final class CardMoments {
    nonisolated struct Moment: Equatable, Sendable {
        nonisolated enum Kind: Equatable, Sendable {
            case arrival, receive, snap, dissolve
        }

        let kind: Kind
        /// Distingue dois momentos iguais seguidos no mesmo cartão: cada um toca de novo.
        let serial: Int
        /// Quando começou, no relógio monótono (`ProcessInfo.systemUptime`).
        let startedAt: TimeInterval

        var duration: Double {
            switch kind {
            case .arrival: 0.25
            case .receive: 0.3
            case .snap: 0.25
            case .dissolve: CardMoments.dissolveDuration
            }
        }

        /// Quanto depois do fim o momento ainda vale tocar. O cartão que nasce junto com o momento só o recebe quando a tela ocupada
        /// libera o `onChange`, uma pausa de alguns quadros; sem esta folga, essa pausa faria o momento se perder.
        static let slack: TimeInterval = 0.3

        /// Se ainda vale tocar agora, até `slack` depois do fim. Um cartão que aparece depois disso (volta de outra aba, mural
        /// reaberto) não repete um momento velho; um que nasce junto com o momento (o cartão recém-criado) toca.
        func isFresh(at now: TimeInterval) -> Bool {
            now - startedAt < duration + Self.slack
        }

        /// Se o cartão deve tocar este momento agora: ele ainda está fresco e não é o que o cartão já tocou (`playedSerial` é a série
        /// do último que tocou aqui, se houve). Um momento novo no mesmo cartão tem série nova e toca de novo.
        func shouldPlay(afterSerial playedSerial: Int?, at now: TimeInterval) -> Bool {
            serial != playedSerial && isFresh(at: now)
        }
    }

    /// O momento de um cartão, num objeto próprio: só o cartão que ganhou um momento é reavaliado, e não todos os do mural.
    @MainActor
    @Observable
    final class Slot {
        fileprivate(set) var moment: Moment?
    }

    /// Como o cartão aparece na chegada, com `progress` de 0 a 1: cresce de 96 % a 100 % e ganha opacidade, com desaceleração no fim.
    /// Sem filtro e sem luz: é uma entrada simples, no padrão do sistema.
    nonisolated static func arrivalLook(progress: Double) -> (scale: Double, opacity: Double) {
        let t = min(max(progress, 0), 1)
        let eased = 1 - (1 - t) * (1 - t) * (1 - t)
        return (0.96 + 0.04 * eased, eased)
    }

    /// Escala e opacidade do cartão num momento, com `progress` de 0 a 1 (sem momento, o cartão como está). Só escala e
    /// opacidade, nada de filtro: receber é um pulso de 3 %, encaixar um de 1,5 %, e o apagado some encolhendo até 96 %
    /// (e fica em opacidade 0 no fim, até o canvas tirá-lo).
    nonisolated static func look(of kind: Moment.Kind?, progress: Double) -> (scale: Double, opacity: Double) {
        let t = min(max(progress, 0), 1)
        let pulse = sin(Double.pi * t)
        switch kind {
        case nil: return (1, 1)
        case .arrival: return arrivalLook(progress: t)
        case .receive: return (1 + 0.03 * pulse, 1)
        case .snap: return (1 + 0.015 * pulse, 1)
        case .dissolve: return (1 - 0.04 * t, 1 - t)
        }
    }

    /// Quanto o cartão apagado leva para se desfazer, em segundos.
    nonisolated static let dissolveDuration: Double = 0.32

    /// Até quantos cartões ganham o momento de uma vez. Passou disso (colar 50 fotos), NENHUM toca: uma chuva de pulsos em
    /// posições soltas deixa de ser um detalhe discreto.
    static let maximumAtOnce = 8

    /// Um cartão apagado que ainda se desfaz na tela: o cartão como era e onde ele ficava na pilha do mural.
    struct Departure: Equatable {
        let item: BoardItem
        /// O cartão solto que vinha logo antes e o que vinha logo depois dele na ordem do mural: o desenho o devolve a esse ponto da
        /// pilha, e o cartão não pula para cima dos vizinhos que o cobriam (nem passa por baixo dos que ele cobria).
        let after: UUID?
        let before: UUID?
        /// A posição dele na ordem do mural, para vários apagados juntos voltarem em ordem.
        let index: Int
    }

    /// Os cartões apagados que ainda se desfazem na tela. O modelo já os tirou (apagar vale na hora, com desfazer), mas a view de
    /// cada um continua montada, com a mesma identidade, até o fim do momento: o canvas os acrescenta à lista que desenha
    /// (`drawing(_:in:)`). Só os cartões da ação, no máximo `maximumAtOnce`.
    private(set) var departing: [UUID: Departure] = [:]

    @ObservationIgnored private var slots: [UUID: Slot] = [:]
    @ObservationIgnored private var serial = 0

    /// A caixa do cartão, criada na primeira leitura.
    func slot(for id: UUID) -> Slot {
        if let slot = slots[id] { return slot }
        let slot = Slot()
        slots[id] = slot
        return slot
    }

    func moment(for id: UUID) -> Moment? {
        slots[id]?.moment
    }

    func start(_ kind: Moment.Kind, for ids: some Sequence<UUID>, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        // Um a mais que o teto basta para saber que passou dele, sem percorrer uma lista enorme.
        let targets = Array(ids.prefix(Self.maximumAtOnce + 1))
        // Um cartão que volta (desfazer logo depois de apagar) sai da lista dos que se desfazem, mesmo que ele não toque nada.
        if !departing.isEmpty { for id in targets { departing[id] = nil } }
        guard targets.count <= Self.maximumAtOnce else { return }
        for id in targets {
            serial &+= 1
            slot(for: id).moment = Moment(kind: kind, serial: serial, startedAt: now)
        }
    }

    /// Quais tipos se desfazem. A pasta mostra o que tem dentro, e isso já saiu do modelo quando o momento começa.
    nonisolated static func dissolves(_ kind: ItemKind) -> Bool {
        kind != .folder
    }

    /// Faz os cartões apagados (`departures`, tirados do modelo ANTES de apagar) se desfazerem. Passou do teto de uma vez
    /// (apagar 30 cartões), nenhum se desfaz: somem secos, como sem o efeito. Chamar DEPOIS de apagar: `forget` zera a caixa do cartão.
    func dissolve(_ departures: [Departure], now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard departures.count <= Self.maximumAtOnce else { return }
        let targets = departures.filter { Self.dissolves($0.item.kind) }
        guard !targets.isEmpty else { return }
        var serials: [UUID: Int] = [:]
        for departure in targets {
            serial &+= 1
            departing[departure.item.id] = departure
            slot(for: departure.item.id).moment = Moment(kind: .dissolve, serial: serial, startedAt: now)
            serials[departure.item.id] = serial
        }
        let ids = targets.map(\.item.id)
        // Um pouco depois do fim do momento o cartão, já transparente, sai da árvore.
        Task { [weak self] in
            do { try await Task.sleep(for: .seconds(Self.dissolveDuration + 0.1)) } catch { return }
            self?.finishDeparture(of: ids, serials: serials)
        }
    }

    /// O momento acabou: os cartões saem da lista e a caixa deles é esquecida (menos a de quem voltou com outro momento).
    func finishDeparture(of ids: [UUID]) {
        finishDeparture(of: ids, serials: nil)
    }

    func finishDeparture(of ids: [UUID], serials: [UUID: Int]) {
        finishDeparture(of: ids, serials: Optional(serials))
    }

    private func finishDeparture(of ids: [UUID], serials: [UUID: Int]?) {
        for id in ids where serials?[id] == nil || slots[id]?.moment?.serial == serials?[id] {
            guard departing.removeValue(forKey: id) != nil else { continue }
            if slots[id]?.moment?.kind == .dissolve { slots[id] = nil }
        }
    }

    func isDeparting(_ id: UUID) -> Bool {
        departing[id] != nil
    }

    /// A lista de cartões a desenhar: a do canvas mais os que ainda se desfazem e o modelo já não tem, cada um no ponto da pilha em
    /// que estava (logo depois do cartão que vinha antes dele; sem esse, logo antes do que vinha depois; sem nenhum dos dois à vista,
    /// por último).
    func drawing(_ items: [BoardItem], in model: BoardModel) -> [BoardItem] {
        guard !departing.isEmpty else { return items }
        let gone = departing.values.filter { model.item(id: $0.item.id) == nil }.sorted { $0.index < $1.index }
        guard !gone.isEmpty else { return items }
        var result = items
        for departure in gone {
            if let after = departure.after, let at = result.firstIndex(where: { $0.id == after }) {
                result.insert(departure.item, at: at + 1)
            } else if let before = departure.before, let at = result.firstIndex(where: { $0.id == before }) {
                result.insert(departure.item, at: at)
            } else {
                result.append(departure.item)
            }
        }
        return result
    }

    /// O cartão saiu do mural: a caixa dele não é mais lida.
    func forget(_ id: UUID) {
        slots[id] = nil
    }
}

/// O momento de um cartão como escala e opacidade comuns (`CardMoments.look`), sem filtro: um filtro Metal, mesmo desligado, faz o
/// SwiftUI achatar o cartão numa imagem e tirar dele as views do AppKit (a prévia de vídeo). O cartão fica sempre no mesmo ramo, e
/// fora de um momento os dois modificadores são a identidade.
///
/// O animador só toca quando o gatilho muda, e termina parado no valor final. Por isso o gatilho é uma contagem desta view, que sobe
/// a cada momento novo e também quando o cartão nasce junto com o momento (`onChange(initial:)`), e cada toque recomeça do zero.
struct CardMomentEffect: ViewModifier {
    let moments: CardMoments?
    let id: UUID
    /// Falso com Reduzir Movimento: sem animação (o cartão apagado some direto).
    let isEnabled: Bool
    /// O cartão já saiu do modelo e só termina de se desfazer. Vem do canvas, e não de uma leitura daqui, para só o cartão que
    /// se desfaz ser reavaliado (a caixa dele foi zerada ao apagar, e a view precisa ler a nova).
    var isDeparting = false

    @Environment(\.visualEffectsLevel) private var level
    @State private var plays = 0
    @State private var playing: CardMoments.Moment?
    /// O momento que o `onChange` recebeu já vencido e não tocou.
    @State private var skippedSerial: Int?

    func body(content: Content) -> some View {
        let animates = isEnabled && level != .off
        let moment = animates ? moments?.slot(for: id).moment : nil
        // O primeiro `body` do cartão que nasce roda antes do `onChange` marcar `playing`: o momento atual já vale aqui, para a
        // chegada começar em opacidade 0 em vez de piscar o cartão inteiro por um quadro. O que o `onChange` pulou deixa de valer.
        let pending = moment.flatMap {
            $0.serial != skippedSerial && $0.shouldPlay(afterSerial: nil, at: ProcessInfo.processInfo.systemUptime) ? $0 : nil
        }
        let current = playing ?? pending
        let duration = playing?.duration ?? 0.3
        // Sem animação, o cartão que se desfaz some na hora: ele só espera o canvas tirá-lo.
        let vanished = isDeparting && !animates
        content
            .keyframeAnimator(initialValue: 0.0, trigger: plays) { content, progress in
                // O animador volta ao valor inicial quando o conteúdo troca de ramo (o `HeroSlot` vira um espaço vazio com a página
                // do cartão aberta e volta ao fechar): a chegada já tocada era desenhada de novo do começo, e o cartão ficava em 96 %,
                // transparente e sem receber clique. Momento vencido não se desenha; só o que se desfaz fica até o canvas tirá-lo.
                let kind = current.flatMap {
                    $0.kind == .dissolve || $0.isFresh(at: ProcessInfo.processInfo.systemUptime) ? $0.kind : nil
                }
                let look = CardMoments.look(of: kind, progress: progress)
                content
                    .scaleEffect(look.scale)
                    .opacity(vanished ? 0 : look.opacity)
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.0)
                    LinearKeyframe(1.0, duration: duration)
                }
            }
            .onChange(of: moment, initial: true) { _, new in
                guard let new else { return }
                guard new.shouldPlay(afterSerial: playing?.serial, at: ProcessInfo.processInfo.systemUptime) else {
                    // Vencido aqui, mas fresco no primeiro `body` (a tela levou mais que a folga para entregar o `onChange`): o
                    // cartão ficou em opacidade 0 e nada mais o redesenharia até o mural ser mexido. Pular redesenha já sem ele.
                    if new.serial != playing?.serial { skippedSerial = new.serial }
                    return
                }
                playing = new
                plays &+= 1
            }
            // O cartão apagado ainda na tela é só um desenho: não recebe clique nem arrasto e não existe para a leitura de tela.
            .allowsHitTesting(!isDeparting)
            .accessibilityHidden(isDeparting)
    }
}

#if DEBUG
/// Cada momento parado no pico, ao lado do cartão sem efeito: a prévia não anima.
private struct CardMomentsPreview: View {
    private let samples: [(String, CardMoments.Moment.Kind?, Double)] = [
        ("Sem efeito", nil, 0), ("Pasta recebe", .receive, 0.5), ("Encaixe", .snap, 0.5), ("Apagando", .dissolve, 0.5),
    ]

    var body: some View {
        HStack(spacing: 20) {
            ForEach(samples, id: \.0) { title, kind, progress in
                let look = CardMoments.look(of: kind, progress: progress)
                VStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Reunião de planejamento").font(.headline)
                        Text("20:00 – 21:00").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(width: 160, height: 110, alignment: .topLeading)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.cardCorner))
                    .scaleEffect(look.scale)
                    .opacity(look.opacity)
                    Text(title).font(.caption)
                }
            }
        }
        .padding(20)
        .background(Theme.canvas)
    }
}

#Preview("Momentos dos cartões", traits: .fixedLayout(width: 860, height: 200)) {
    CardMomentsPreview()
}
#endif

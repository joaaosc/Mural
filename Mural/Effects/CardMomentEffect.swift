import SwiftUI

/// Os momentos curtos dos cartões de um mural: chegar (criado, colado, solto ou devolvido pelo desfazer), receber um cartão (pasta) e
/// encaixar num tamanho. Cada cartão guarda só o último; um novo substitui o anterior e toca de novo.
@MainActor
@Observable
final class CardMoments {
    struct Moment: Equatable {
        enum Kind: Equatable {
            case arrival, receive, snap
        }

        let kind: Kind
        /// Distingue dois momentos iguais seguidos no mesmo cartão: cada um toca de novo.
        let serial: Int

        var duration: Double {
            switch kind {
            case .arrival: 0.45
            case .receive: 0.3
            case .snap: 0.25
            }
        }

        /// O modo do shader `muralCardMoment`.
        var mode: Float {
            switch kind {
            case .arrival: 0
            case .receive: 1
            case .snap: 2
            }
        }
    }

    /// Quantos cartões ganham o momento de uma vez: colar 50 fotos não liga 50 filtros ao mesmo tempo.
    static let maximumAtOnce = 12

    // shortcut: o dicionário só cresce durante a sessão (alguns bytes por cartão que teve um momento); tirar uma entrada mudaria o
    // gatilho do cartão e o momento tocaria de novo. Trocar por limpeza ao fim de cada momento se a sessão passar de dezenas de milhares.
    private(set) var latest: [UUID: Moment] = [:]
    @ObservationIgnored private var serial = 0

    func start(_ kind: Moment.Kind, for ids: some Sequence<UUID>) {
        for id in ids.prefix(Self.maximumAtOnce) {
            serial &+= 1
            latest[id] = Moment(kind: kind, serial: serial)
        }
    }
}

/// O momento de um cartão num filtro só (`layerEffect`), ligado apenas enquanto ele toca: em repouso não há filtro nenhum, e o
/// cartão fica sempre no mesmo ramo (o filtro liga e desliga por `isEnabled`, como o de esmaecer).
struct CardMomentEffect: ViewModifier {
    let moments: CardMoments?
    let id: UUID
    let size: CGSize
    /// Falso com Reduzir Movimento e no vídeo (o player do AppKit não desenha dentro de um filtro).
    let isEnabled: Bool

    func body(content: Content) -> some View {
        // Lido aqui, e não no corpo do mural: um momento novo reavalia só este modificador.
        let moment = isEnabled ? moments?.latest[id] : nil
        content.keyframeAnimator(initialValue: 0.0, trigger: moment) { content, progress in
            content.layerEffect(
                ShaderLibrary.default.muralCardMoment(
                    .float2(size), .float(moment?.mode ?? 0), .float(Float(progress)), .float(Float(moment?.duration ?? 0))),
                maxSampleOffset: CGSize(width: 8, height: 8),
                isEnabled: moment != nil && progress > 0 && progress < 1)
        } keyframes: { _ in
            LinearKeyframe(1.0, duration: moment?.duration ?? 0.3)
        }
    }
}

#if DEBUG
/// Cada momento parado num instante, ao lado do cartão sem filtro: a prévia não anima, então mostra o pico de cada um.
#Preview("Momentos dos cartões", traits: .fixedLayout(width: 760, height: 200)) {
    let size = CGSize(width: 160, height: 110)
    let samples: [(String, Float, Double, Double)] = [
        ("Sem filtro", -1, 0, 0), ("Chegada", 0, 0.12, 0.45), ("Pasta recebe", 1, 0.5, 0.3), ("Encaixe", 2, 0.45, 0.25),
    ]
    HStack(spacing: 20) {
        ForEach(samples, id: \.0) { title, mode, progress, duration in
            VStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Reunião de planejamento").font(.headline)
                    Text("20:00 – 21:00").font(.caption).foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.cardCorner))
                .layerEffect(
                    ShaderLibrary.default.muralCardMoment(
                        .float2(size), .float(mode), .float(Float(progress)), .float(Float(duration))),
                    maxSampleOffset: CGSize(width: 8, height: 8), isEnabled: mode >= 0)
                Text(title).font(.caption)
            }
        }
    }
    .padding(20)
    .background(Theme.canvas)
}
#endif

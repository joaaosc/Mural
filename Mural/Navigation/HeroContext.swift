import SwiftUI

/// Liga um cartão à tela que ele abre, para a tela "crescer" a partir do cartão.
///
/// No macOS a transição de zoom da navegação não existe; aqui o cartão some e a
/// tela de destino entra na mesma animação, com o mesmo id, e o SwiftUI interpola
/// os dois retângulos. Com Reduzir Movimento ligado, o efeito é desligado.
struct HeroContext {
    var namespace: Namespace.ID
    var isEnabled: Bool
    /// Ids dos cartões abertos agora (o cartão dá lugar a um espaço vazio).
    var presented: Set<UUID>

    /// O que o cartão `id` precisa da transição. Entregar o conjunto inteiro a cada cartão faria todos reavaliarem sempre que
    /// ele muda (ao entrar e ao sair de uma pasta); com só o booleano deste cartão, o valor dos outros não muda.
    func card(_ id: UUID) -> CardHero {
        CardHero(namespace: namespace, isEnabled: isEnabled, isPresented: presented.contains(id))
    }

    /// O cartão `id` na prévia de uma pasta: fora da transição. Ele repete um cartão da página da pasta, e com o mesmo id os dois
    /// viravam um par quando a pasta abria: os da prévia, de saída, saltavam para o lugar dos da página já no primeiro quadro,
    /// opacos e em tamanho cheio, antes de a página crescer. Continua dando lugar ao vazio quando está aberto.
    func peekCard(_ id: UUID) -> CardHero {
        CardHero(namespace: namespace, isEnabled: false, isPresented: presented.contains(id))
    }
}

/// A transição vista de um cartão: o espaço de nomes, se ela está ligada e se é este cartão que está aberto.
struct CardHero {
    var namespace: Namespace.ID
    var isEnabled: Bool
    var isPresented: Bool
}

/// A profundidade de abrir uma pasta: o mural que fica para trás recua um pouco e esmaece, e o conteúdo da pasta chega à frente.
/// É o gesto de abrir um contêiner nos apps do sistema (uma pasta na tela de início, um álbum no Fotos): quem olha entende para onde
/// foi sem que nada brilhe. São só escala e opacidade, na mesma animação da navegação, para os dois movimentos andarem juntos.
enum FolderDepth {
    /// O tamanho do mural atrás da pasta aberta. Com 3 % a menos o recuo se nota durante a abertura, e a margem que ele descobre
    /// (uns 18 pt numa janela de 1 240) mostra a mesma cor do mural, então não aparece moldura em volta.
    static let recededScale = 0.97
    /// Quanto do mural continua à vista depois de recuar. Ele esmaece sobre a própria cor, sem escurecer nem clarear a janela:
    /// abaixo disso os cartões pareceriam desligados, e acima o recuo dependeria só da escala.
    static let recededOpacity = 0.82
    /// De que tamanho o conteúdo da pasta parte ao entrar (e para o qual volta ao sair). Fica bem perto de 1 porque a página já
    /// cresce a partir do cartão: é só o bastante para o conteúdo chegar junto com ela, em vez de apenas aparecer.
    static let contentEntryScale = 0.985

    /// Se `destination` pede a profundidade: só uma pasta, e só com os efeitos curtos permitidos (o nível de Ajustes › Aparência e
    /// Reduzir Movimento). Para o mural, pergunta-se pelo primeiro nível aberto, que é o que está logo à frente dele; a página de um
    /// cartão não é um contêiner e abre como antes.
    static func applies(to destination: Destination?, level: VisualEffectsLevel, reduceMotion: Bool) -> Bool {
        guard case .collection = destination else { return false }
        return level.allowsTransient(reduceMotion: reduceMotion)
    }
}

/// Escala em torno do centro que só vale no desenho (usada com `ignoredByLayout()`): quem está dentro continua medindo e se
/// posicionando como se ela não existisse. Com o `scaleEffect` comum, a página da pasta perdia a área segura enquanto a escala
/// valia: o conteúdo descia a altura da barra da janela durante a transição e pulava de volta no último quadro.
nonisolated struct CenteredScale: GeometryEffect {
    var scale: Double

    var animatableData: Double {
        get { scale }
        set { scale = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        return ProjectionTransform(
            CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: scale, y: scale)
                .translatedBy(x: -center.x, y: -center.y))
    }
}

extension View {
    /// Escala de `FolderDepth`, só no desenho (`CenteredScale`).
    func depthScale(_ scale: Double) -> some View {
        modifier(CenteredScale(scale: scale).ignoredByLayout())
    }
}

extension AnyTransition {
    /// A entrada e a saída do conteúdo de uma página: opacidade e, a partir de `scale`, a escala de `FolderDepth` (1 = só opacidade).
    static func pageContent(scale: Double) -> AnyTransition {
        .opacity.combined(
            with: .modifier(
                active: CenteredScale(scale: scale).ignoredByLayout(), identity: CenteredScale(scale: 1).ignoredByLayout()))
    }
}

extension View {
    @ViewBuilder
    func heroLink(_ id: UUID, _ context: HeroContext) -> some View {
        if context.isEnabled {
            matchedGeometryEffect(id: id, in: context.namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func heroLink(_ id: UUID, _ card: CardHero) -> some View {
        if card.isEnabled {
            matchedGeometryEffect(id: id, in: card.namespace)
        } else {
            self
        }
    }
}

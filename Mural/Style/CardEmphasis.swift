import SwiftUI

extension EnvironmentValues {
    /// Cartão esmaecido mantém a miniatura estática, sem tocar a prévia de vídeo. É um booleano, e não o destaque, para
    /// os leitores não serem reavaliados a cada quadro da animação de esmaecer.
    @Entry var cardIsDimmed = false
}

extension View {
    /// Esmaece um cartão sem deixá-lo transparente.
    ///
    /// A cor do cartão se aproxima da cor do mural na proporção `1 - emphasis`, como fazia a
    /// opacidade, mas o cartão continua sólido: o que está atrás dele (outro cartão, a mídia
    /// guardada atrás da folha da pasta) não aparece através. Com `emphasis` igual a 1, o
    /// cartão fica como está e nada é misturado.
    ///
    /// `usesShader` precisa ser fixo para o mesmo cartão (venha do tipo, por `CardEmphasisEffect.usesShader(for:)`):
    /// mudar o valor recria o cartão.
    func cardEmphasis(_ emphasis: Double, usesShader: Bool = true) -> some View {
        modifier(CardEmphasisEffect(emphasis: emphasis, usesShader: usesShader))
    }
}

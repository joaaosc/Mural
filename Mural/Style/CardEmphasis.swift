import MuralKit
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
    /// `kind` só dá o canto da cobertura e não muda para o mesmo cartão.
    func cardEmphasis(_ emphasis: Double, kind: ItemKind) -> some View {
        modifier(CardEmphasisEffect(emphasis: emphasis, kind: kind))
    }
}

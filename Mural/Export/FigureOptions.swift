import CoreGraphics
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// Como a figura de um gráfico sai do app: o tipo do arquivo, o tamanho em que ela vai aparecer e o fundo.
struct FigureOptions: Equatable {
    enum Format: CaseIterable {
        case pdf, png

        var contentType: UTType { self == .pdf ? .pdf : .png }
        /// Nomes de tipos de arquivo: iguais em todos os idiomas.
        var name: String { self == .pdf ? "PDF" : "PNG" }
    }

    enum Size: CaseIterable {
        case column, page, slide

        /// Em pontos: 72 por polegada, como o PDF, o Word e o Pages medem. 8,5 cm, 17 cm e uma tela 16:9.
        var points: CGSize {
            switch self {
            case .column: CGSize(width: 241, height: 190)
            case .page: CGSize(width: 482, height: 300)
            case .slide: CGSize(width: 960, height: 540)
            }
        }

        /// O texto no tamanho final: colada sem mudar de tamanho, a figura combina com o texto em volta.
        var fontSize: CGFloat { [.column: 7, .page: 9, .slide: 18][self] ?? 9 }

        /// 600 pontos por polegada no papel; no slide, uma tela 4K.
        var pixelScale: CGFloat { self == .slide ? 4 : 600 / 72 }

        var title: LocalizedStringKey {
            switch self {
            case .column: "Coluna de artigo (8,5 cm)"
            case .page: "Largura da página (17 cm)"
            case .slide: "Slide (16:9)"
            }
        }
    }

    var format = Format.pdf
    var size = Size.page
    var isTransparent = false
    var showsTitle = true
}

import AppKit
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

/// O Markdown de `text` formatado, só para ler: sem dobra de parágrafos e sem botões. Uma linha só com imagem ou com cartão
/// embutido (`mural-card:`) aparece pelo texto alternativo, a menos que o chamador ponha `stretchMarkdownImage` no ambiente. As
/// fontes vêm de `stretchMarkdownStyle`, também do ambiente.
///
/// Fica numa view própria: a segmentação só é refeita quando o texto muda, e não a cada passo da rolagem.
public struct MarkdownPreview: View {
    private let text: String

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        let result = NoteFolding.unfolded(text)
        if let layout = MarkdownRows(result) {
            LazyMarkdownView(result: result, layout: layout)
        } else {
            StretchMarkdownView(result: result, state: StretchState(document: result.document))
        }
    }
}

extension StretchMarkdownStyle {
    /// A prévia do editor de texto: o corpo e o código na letra escolhida para o campo, para o texto não mudar de tamanho ao alternar.
    static func editorPreview(_ fonts: EditorFonts) -> StretchMarkdownStyle {
        StretchMarkdownStyle(body: Font(fonts.body as CTFont), code: Font(fonts.code as CTFont), markColor: .yellow.opacity(0.4))
    }
}

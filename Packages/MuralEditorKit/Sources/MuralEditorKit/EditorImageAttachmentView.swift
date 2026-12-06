import AppKit
import SwiftUI

/// A imagem colada no editor, ainda só na memória: cabe na largura do anexo, com o canto arredondado dos cartões do tema.
struct EditorImageAttachmentView: View {
    let image: NSImage?
    let alt: String
    let cornerRadius: CGFloat

    /// O nome da imagem para a leitura de tela quando ela não tem texto alternativo.
    static var defaultLabel: String {
        String(localized: "Imagem", bundle: #bundle, comment: "Nome dado pela leitura de tela a uma imagem do texto sem descrição.")
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: EmbeddedTextAttachment.maximumWidth, alignment: .leading)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityLabel(alt.isEmpty ? Self.defaultLabel : alt)
        .accessibilityAddTraits(.isImage)
    }
}

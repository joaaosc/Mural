import MuralKit
import SwiftUI

/// "Compartilhar ou exportar" da barra da janela: salvar o mural como imagem ou como cópia `.buvard`, ou enviar um dos dois
/// pela folha de compartilhamento do sistema. A imagem e a cópia só são preparadas quando a pessoa escolhe um destino.
struct ShareExportToolbarMenu: View {
    let tabs: MuralTabs

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let tab = tabs.selected
        let session = tab?.session
        let name =
            session?.title
            ?? String(localized: "Mural", comment: "Nome de recuo quando o título do mural não está disponível ao compartilhar")
        Menu {
            if let session {
                Button("Exportar como Imagem…") { session.exportImage(colorScheme: colorScheme) }
                    .disabled(!session.canExportImage)
                Button("Salvar uma Cópia…") { session.presentSaveCopyOptions() }
                    .disabled(!session.actions.canSaveCopy)
                Divider()
                let preview = SharePreview(name, image: previewImage(for: tab?.boardID))
                ShareLink(
                    "Enviar Imagem…",
                    item: BoardImageShare { [colorScheme] in
                        try await session.imageFileForSharing(colorScheme: colorScheme)
                    },
                    preview: preview
                )
                .disabled(!session.canExportImage)
                ShareLink(
                    "Enviar Cópia…",
                    item: BoardCopyShare { try await session.copyFileForSharing() },
                    preview: preview
                )
                .disabled(!session.canBeginSaveCopy)
            }
        } label: {
            Label("Compartilhar ou exportar", systemImage: "square.and.arrow.up")
                .labelStyle(.iconOnly)
        }
        .menuIndicator(.hidden)
        // Hospedado na barra da janela (AppKit): sem borda própria, o vidro é o da barra.
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .controlSize(.large)
        .frame(width: WindowToolbar.shareLabelSide, height: WindowToolbar.shareLabelSide)
        .contentShape(.rect)
        .disabled(!Self.isEnabled(in: tabs))
        .help("Compartilhar ou exportar o mural")
        .accessibilityIdentifier("toolbar-share")
    }

    /// Sem mural carregado na frente o menu não responde. A mesma regra vale para a cópia do menu na barra (modo só texto e
    /// menu »), que não é uma view.
    static func isEnabled(in tabs: MuralTabs) -> Bool {
        tabs.selected?.session.model != nil && tabs.hasVisibleBoard
    }

    /// A capa do mural, se já existe; senão, o símbolo dos murais.
    private func previewImage(for boardID: BoardID?) -> Image {
        if let boardID, let cover = tabs.covers?[boardID] {
            return Image(decorative: cover, scale: BoardCoverRenderer.scale)
        }
        return Image(systemName: "rectangle.on.rectangle")
    }
}

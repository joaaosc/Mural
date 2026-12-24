import MuralKit
import SwiftUI

/// O desenho de um cartão de link a partir do estado guardado: a imagem de prévia da página (ou, sem ela, o monograma do
/// site) no topo e, abaixo, o site, o título e o resumo.
///
/// Serve ao cartão solto (`LinkCard`) e ao link embutido numa nota (`EmbeddedCardView`); a busca da prévia fica com quem
/// o usa. As fontes seguem a escala compartilhada das notas.
struct LinkCardContent: View {
    let link: LinkInfo
    let title: String
    /// Maior lado, em pixels, da imagem de prévia; sobe quando o cartão é ampliado.
    var imageMaxPixelSize = LinkCard.imageMaxPixelSize

    @Environment(\.linkPreviewFiles) private var files
    @Environment(\.showsLinkPreviews) private var showsLinkPreviews

    private var host: String { link.displayHost }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cover
            VStack(alignment: .leading, spacing: 3) {
                siteRow
                Text(title)
                    .font(CardType.title)
                    .lineLimit(2)
                if showsLinkPreviews, let summary = link.summary, !summary.isEmpty {
                    Text(summary)
                        .font(CardType.body)
                        .foregroundStyle(Theme.cardMetadata)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(Theme.cardShape)
        // A sombra é só do papel: aplicada ao cartão inteiro, a imagem e cada texto ganhariam a sua,
        // e a da imagem cairia sobre o papel logo abaixo dela.
        .background {
            ThemeFill(\.paper, in: Theme.cardShape)
                .cardShadow()
        }
    }

    // MARK: Topo

    /// Área da imagem, sempre na proporção fixa e na largura do cartão: o que passar dela é recortado.
    private var cover: some View {
        Color.clear
            .aspectRatio(LinkCard.imageAspectRatio, contentMode: .fit)
            .overlay { coverContent }
            .clipped()
            // A altura vem só da largura, qualquer que seja a altura que o cartão receba.
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A imagem de prévia, se o arquivo está na pasta e permitido nesta superfície; sem ele, o monograma.
    @ViewBuilder
    private var coverContent: some View {
        if showsLinkPreviews, let name = link.previewImageFile, let url = files?.existingURL(for: name) {
            ThumbnailView(url: url, kind: .image, maxPixelSize: imageMaxPixelSize)
        } else {
            monogram
        }
    }

    /// Sem imagem: a inicial do site (branca ou escura, a que se lê melhor) sobre uma cor que só depende do host.
    @ViewBuilder
    private var monogram: some View {
        let background = Color(hue: LinkMonogram.hue(for: host), saturation: 0.35, brightness: 0.82)
        background
            .overlay {
                Text(LinkMonogram.letter(for: host))
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .glyphColor(on: background)
                    .accessibilityHidden(true)
            }
    }

    // MARK: Site

    private var siteRow: some View {
        HStack(spacing: 3) {
            siteIcon
            Text(link.displaySiteName)
                .font(CardType.caption.weight(.medium))
                .foregroundStyle(Theme.cardMetadata)
                .lineLimit(1)
        }
    }

    /// O ícone do site, se o arquivo está na pasta e permitido nesta superfície; sem ele, um globo.
    @ViewBuilder
    private var siteIcon: some View {
        if showsLinkPreviews, let name = link.iconFile, let url = files?.existingURL(for: name) {
            ThumbnailView(url: url, kind: .image, maxPixelSize: LinkCard.iconMaxPixelSize, contentMode: .fit)
                .frame(width: 12, height: 12)
                .clipShape(.rect(cornerRadius: Theme.iconCorner))
        } else {
            Image(systemName: "globe")
                .font(CardType.caption)
                .foregroundStyle(Theme.cardMetadata)
                .frame(width: 12, height: 12)
        }
    }
}

extension EnvironmentValues {
    /// Falso na imagem PNG exportada do mural: prévias raspadas de sites de terceiros (`og:image`, favicon, resumo) não saem na exportação.
    @Entry var showsLinkPreviews = true
}

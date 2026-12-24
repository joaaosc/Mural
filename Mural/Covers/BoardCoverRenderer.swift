import CoreGraphics
import MuralKit
import SwiftUI
import os

/// Desenha a capa de um mural numa imagem.
///
/// As miniaturas carregam de forma assíncrona e o `ImageRenderer` desenha uma vez só, lendo o cache de forma síncrona.
/// Por isso as miniaturas que os cartões vão pedir são carregadas antes (`thumbnailRequests`): sem isso, as fotos
/// sairiam como quadros cinza de carregamento.
enum BoardCoverRenderer {
    /// Quantos cartões soltos entram na capa; com mais, ficam os mais recentes.
    static let maximumItems = 120
    /// Pixels por ponto: a capa de 320 × 200 pontos sai com 640 × 400 pixels.
    static let scale: CGFloat = 2

    /// Quantas miniaturas carregam ao mesmo tempo ao preparar uma capa.
    private static let maximumConcurrentThumbnails = 4
    /// Maior lado da miniatura de foto, vídeo e PDF: o padrão do `ThumbnailView`, que o `MediaCard` usa.
    private static let mediaMaxPixelSize = ThumbnailView(url: nil, kind: .image).maxPixelSize
    /// Maior lado das miniaturas do leque da pasta, o mesmo de `FolderPeekTile`.
    private static let folderPeekMaxPixelSize = 240
    private static let signposter = OSSignposter(subsystem: "com.joaocosta.Mural", category: "Capas")

    /// As miniaturas que os cartões da capa vão pedir ao `ThumbnailCache`, na ordem do mural e sem repetir.
    ///
    /// São os mesmos pedidos que cada cartão faz ao ser desenhado (tipo e tamanho inclusive), porque o cache
    /// guarda por endereço, tipo e tamanho: uma miniatura de outro tamanho não serve. Imagens dentro de notas ficam
    /// de fora, e o cartão que depende delas pode sair cinza na capa.
    /// - Parameter linkPreviewFiles: a pasta das prévias dos links e das capas de música do mural; sem ela, só
    ///   foto, vídeo e PDF geram pedidos.
    /// - Parameter includingMusicArtwork: falso na imagem exportada, que não desenha a capa do Apple Music; assim ela não
    ///   ocupa o teto de miniaturas nem dispara o aviso de incompleta.
    static func thumbnailRequests(
        for layout: BoardCoverLayout, model: BoardModel, linkPreviewFiles: LinkPreviewFiles?,
        includingMusicArtwork: Bool = true, includingLinkPreviews: Bool = true
    ) -> [ThumbnailRequest] {
        var requests: [ThumbnailRequest] = []
        var seen = Set<ThumbnailRequest>()
        func add(_ url: URL?, kind: ItemKind, maxPixelSize: Int) {
            guard let url else { return }
            let request = ThumbnailRequest(url: url, kind: kind, maxPixelSize: maxPixelSize)
            if seen.insert(request).inserted { requests.append(request) }
        }

        for item in layout.items {
            switch item.kind {
            case .image, .video, .pdf, .book:
                // `MediaCard`: o arquivo do cartão.
                add(model.fileURL(for: item), kind: item.kind, maxPixelSize: mediaMaxPixelSize)
            case .link:
                // `LinkCard`: a imagem de prévia e o ícone do site, quando permitidos nesta superfície.
                if includingLinkPreviews {
                    if let name = item.link?.previewImageFile {
                        add(linkPreviewFiles?.existingURL(for: name), kind: .image, maxPixelSize: LinkCard.imageMaxPixelSize)
                    }
                    if let name = item.link?.iconFile {
                        add(linkPreviewFiles?.existingURL(for: name), kind: .image, maxPixelSize: LinkCard.iconMaxPixelSize)
                    }
                }
            case .music:
                // `MusicCard`: a capa do álbum, se o arquivo está na pasta.
                if includingMusicArtwork, let music = item.music, let name = music.artworkFile {
                    add(linkPreviewFiles?.existingURL(for: name), kind: .image, maxPixelSize: MusicArtwork(music: music).maxPixelSize)
                }
            case .folder:
                let peeks = FolderPeekItem.latest(
                    model.children(of: item.id), fileURL: model.fileURL(for:),
                    linkPreviewURL: { FolderPeekItem.linkPreviewURL(of: $0, in: linkPreviewFiles) })
                for peek in peeks {
                    // `FolderPeekTile`: foto, vídeo e PDF pelo próprio tipo; link e música pela imagem de prévia.
                    switch peek.kind {
                    case .image, .video, .pdf, .book:
                        add(peek.fileURL, kind: peek.kind, maxPixelSize: folderPeekMaxPixelSize)
                    case .link:
                        if includingLinkPreviews { add(peek.fileURL, kind: .image, maxPixelSize: folderPeekMaxPixelSize) }
                    case .music:
                        if includingMusicArtwork { add(peek.fileURL, kind: .image, maxPixelSize: folderPeekMaxPixelSize) }
                    case .text, .checklist, .sticky, .reminder, .contact, .folder, .audio, .fileReference, .appLink:
                        break
                    }
                }
            case .contact:
                // `ContactCard`: a foto reduzida, se o arquivo está na pasta.
                if let name = item.contact?.thumbnailFile {
                    add(linkPreviewFiles?.existingURL(for: name), kind: .image, maxPixelSize: ContactAvatar.thumbnailMaxPixelSize)
                }
            case .text, .checklist, .sticky, .reminder, .audio, .fileReference, .appLink:
                break
            }
        }
        return requests
    }

    /// Desenha a capa de `board`.
    ///
    /// - Parameters:
    ///   - board: o conteúdo a desenhar (o do disco ou o do modelo vivo).
    ///   - model: o modelo que os cartões consultam (arquivos de `Items/` e conteúdo das pastas). Nada é gravado nele.
    ///   - linkPreviewFiles: a pasta das prévias dos links e das capas de música do mural.
    ///   - palette: o tema do mural (o próprio ou o padrão do app): a capa usa o tom claro dele no fundo e no papel dos
    ///     cartões, qualquer que seja a paleta ativa da janela.
    /// - Returns: a imagem opaca, ou `nil` se o `ImageRenderer` não gerou nenhuma.
    static func render(
        board: Board, model: BoardModel, linkPreviewFiles: LinkPreviewFiles?, palette: ThemePalette
    ) async -> CGImage? {
        let layout = BoardCoverLayout.make(
            for: board, coverWidth: BoardCoverView.size.width, coverHeight: BoardCoverView.size.height,
            maximumItems: maximumItems)

        let warming = signposter.beginInterval("Aquecer miniaturas")
        let warmed = await warm(thumbnailRequests(for: layout, model: model, linkPreviewFiles: linkPreviewFiles))
        signposter.endInterval("Aquecer miniaturas", warming)

        // Sem nada suspenso daqui até o `cgImage`: as miniaturas aquecidas valem pelo `withPinned`, mesmo fora do teto do cache.
        let drawing = signposter.beginInterval("Desenhar capa")
        defer { signposter.endInterval("Desenhar capa", drawing) }
        let renderer = ImageRenderer(
            content: BoardCoverView(layout: layout, model: model, palette: palette)
                .environment(\.linkPreviewFiles, linkPreviewFiles))
        renderer.scale = scale
        renderer.isOpaque = true
        // Os cartões leem o papel de `Theme`; a paleta da capa vale só enquanto o `ImageRenderer` avalia as views.
        return ThumbnailCache.shared.withPinned(warmed) { Theme.withCoverPalette(palette) { renderer.cgImage } }
    }

    /// Quantas miniaturas aquecidas o desenho segura: o teto do cache compartilhado é menor que uma capa cheia de fotos, e
    /// segurar todas de um mural enorme na exportação passaria de 1 GB. É o mesmo limite do aviso de `BoardImageExporter`.
    static let maximumKeptThumbnails = BoardImageExporter.maximumThumbnails

    /// Carrega as miniaturas no cache compartilhado, no máximo `maximumConcurrentThumbnails` por vez, e devolve as primeiras
    /// `maximumKeptThumbnails` prontas para o desenho segurar (`ThumbnailCache.withPinned`). Uma que não carrega (arquivo
    /// ausente ou ilegível) é só ignorada: o cartão sai com o quadro cinza de carregamento.
    static func warm(_ requests: [ThumbnailRequest]) async -> [ThumbnailRequest: CGImage] {
        guard !requests.isEmpty else { return [:] }
        return await withTaskGroup(of: (ThumbnailRequest, CGImage?).self) { group in
            var remaining = requests.makeIterator()
            var kept: [ThumbnailRequest: CGImage] = [:]
            for _ in 0..<maximumConcurrentThumbnails {
                guard let request = remaining.next() else { break }
                group.addTask { (request, await ThumbnailCache.shared.image(for: request)) }
            }
            // Cada miniatura pronta libera a vaga para a próxima.
            while let (request, image) = await group.next() {
                if let image, kept.count < maximumKeptThumbnails { kept[request] = image }
                guard let next = remaining.next() else { continue }
                group.addTask { (next, await ThumbnailCache.shared.image(for: next)) }
            }
            return kept
        }
    }
}

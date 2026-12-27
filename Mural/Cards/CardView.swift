import MuralKit
import StretchTextUI
import SwiftUI

/// Escolhe o visual de um cartão pelo tipo de conteúdo.
struct CardView: View {
    let item: BoardItem
    let model: BoardModel
    var showsFooter = false

    @Environment(\.linkPreviewFiles) private var linkPreviewFiles
    /// A escolha de dobra da nota vem do mural (`boardActions`); sem ele (capa, imagem do mural, boas-vindas), vale o ajuste global.
    @Environment(\.boardActions) private var boardActions
    @Environment(\.foldsNoteParagraphs) private var foldsByDefault
    @Environment(\.systemProviders) private var providers

    var body: some View {
        switch item.kind {
        case .text:
            let folds = boardActions?.foldsParagraphs(for: item.id, byDefault: foldsByDefault) ?? foldsByDefault
            // A dobra depende do quadro do cartão (uma nota longa só dobra o começo que cabe), que o `PaperCard` mede.
            let preview = PaperCard.previewItem(item)
            PaperCard(
                title: preview.title, tint: item.colorTag, tags: showsFooter ? item.tags : [],
                caption: showsFooter ? item.caption : nil
            ) { size in
                model.foldedPreview(for: preview, width: size.width, height: size.height, folds: folds)
            }
            .stretchMarkdownImage { NoteImageView(image: $0, item: item, model: model, maxPixelSize: 240) }
        case .sticky:
            StickyCard(
                text: item.displayText, color: item.stickyColor, tags: showsFooter ? item.tags : [],
                caption: showsFooter ? item.caption : nil
            )
            .colorTagDot(item.colorTag)
        case .checklist:
            ChecklistCard(document: item.checklistDocument, tint: item.colorTag)
        case .link:
            LinkCard(item: item)
                .colorTagDot(item.colorTag)
        case .reminder:
            if let reminder = item.reminder {
                ReminderCard(reminder: reminder, accessNotice: SystemAccessNotice.reminders(providers.reminders))
                    .colorTagDot(item.colorTag)
            }
        case .music:
            MusicCard(item: item)
                .colorTagDot(item.colorTag)
        case .contact:
            if let contact = item.contact {
                ContactCard(contact: contact)
                    .colorTagDot(item.colorTag)
            }
        case .fileReference:
            if let reference = item.fileReference {
                FileReferenceCard(reference: reference)
                    .colorTagDot(item.colorTag)
            } else {
                CardTitleFallback(title: item.title)
            }
        case .appLink:
            if let snapshot = item.appLink {
                AppLinkCard(
                    snapshot: snapshot, title: item.title, itemID: item.id, titleSetByUser: item.titleSetByUser, model: model,
                    footerTags: showsFooter ? item.tags : [], footerCaption: showsFooter ? item.caption : nil
                )
                .colorTagDot(item.colorTag)
            } else {
                CardTitleFallback(title: item.title)
            }
        case .table:
            if let table = item.table {
                TableCard(title: item.title, table: table)
                    .colorTagDot(item.colorTag)
            } else {
                CardTitleFallback(title: item.title)
            }
        case .audio:
            AudioCard(url: model.fileURL(for: item), title: item.title)
                .colorTagDot(item.colorTag)
        case .book:
            if let url = model.fileURL(for: item) {
                BookCard(title: item.title, origin: .file(url))
                    .colorTagDot(item.colorTag)
            } else {
                CardTitleFallback(title: item.title)
            }
        case .image, .video, .pdf:
            let url = model.fileURL(for: item)
            // A foto sempre preenche o cartão. No tamanho com a proporção do arquivo ("Foto inteira"), preencher já mostra a
            // imagem toda; em qualquer outro, o recorte é o mesmo durante o arrasto do canto e depois dele.
            MediaCard(
                url: url, kind: item.kind, previewVideoURL: item.kind == .video ? url : nil, hasCaptionStrip: item.hasCaptionStrip
            )
            .colorTagDot(item.colorTag)
        case .folder:
            let children = model.children(of: item.id)
            FolderCard(
                folder: item,
                itemCount: children.count,
                peeks: FolderPeekItem.latest(
                    children, fileURL: model.fileURL(for:),
                    linkPreviewURL: { FolderPeekItem.linkPreviewURL(of: $0, in: linkPreviewFiles) })
            )
        }
    }
}

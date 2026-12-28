import AppKit
import MuralKit
import SwiftUI

/// Nível 3: escolhe a tela de detalhe pelo tipo e mostra a pílula de ações (o link tem a própria).
struct ItemDetailView: View {
    let item: BoardItem
    let model: BoardModel
    let session: BoardWindowSession?
    var onClose: () -> Void
    /// Abre o editor de etiquetas do cartão (o mesmo de "Adicionar/Editar etiquetas…"); `nil` nas prévias.
    var onEditTags: ((UUID) -> Void)?

    @State private var isConfirmingDelete = false
    /// Zoom da janela; `nil` nas prévias.
    @Environment(DetailZoomController.self) private var zoom: DetailZoomController?

    var body: some View {
        content
            .environment(\.detailTextScale, zoom?.textScale ?? 1)
            .modifier(TextFitScaleReporter(kind: item.kind, zoom: zoom))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if item.kind != .folder, !item.tags.isEmpty {
                    DetailTagsRow(
                        tags: item.tags,
                        leadingReserve: DetailZoomController.tagsLeadingReserve(backButtonWidth: zoom?.backButtonWidth ?? 0),
                        trailingReserve: DetailZoomController.tagsTrailingReserve(pillWidth: zoom?.pillWidth ?? 0)
                    ) { onEditTags?(item.id) }
                }
            }
            .overlay(alignment: .bottom) {
                if item.kind != .link {
                    ActionPill(actions: actions)
                        .nowPlayingObstacle()
                        .padding(.bottom, 22)
                }
            }
            .confirmationDialog("Apagar “\(CardAccessibilityValue.name(for: item))”?", isPresented: $isConfirmingDelete) {
                Button("Apagar", role: .destructive) {
                    onClose()
                    if let session { session.delete(item.id) } else { model.delete(item.id) }
                }
            } message: {
                Text(ItemKind.deleteWarning(for: item, childCount: 0))
            }
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .image:
            ImageDetailView(item: item, model: model, session: session)
        case .video:
            VideoDetailView(
                url: model.fileURL(for: item), title: item.title, shownTitle: item.shownMediaTitle)
        case .audio:
            AudioDetailView(itemID: item.id, url: model.fileURL(for: item), title: item.title, owner: ObjectIdentifier(model)) {
                [weak model] in
                model?.lastError = String(
                    localized: "Não foi possível tocar este áudio.", comment: "Aviso quando o áudio do cartão não toca")
            }
        case .fileReference:
            FileReferenceDetailView(item: item, model: model)
        case .appLink:
            AppLinkDetailView(item: item, model: model, session: session).id(item.id)
        case .pdf:
            PDFDetailView(itemID: item.id, url: model.fileURL(for: item), session: session)
        case .book:
            BookDetailView(item: item, fileURL: model.fileURL(for: item), session: session).id(item.id)
        case .text, .sticky:
            TextDetailView(item: item, model: model, session: session)
        case .link:
            LinkDetailView(item: item, model: model) { isConfirmingDelete = true }
        case .reminder:
            ReminderDetailView(item: item)
        case .contact:
            ContactDetailView(item: item)
        case .music:
            MusicDetailView(item: item, session: session)
        case .checklist:
            ChecklistDetailView(item: item, model: model, session: session)
        case .table:
            if let table = item.table {
                TableDetailView(item: item, table: table, session: session).id(item.id)
            }
        case .plot:
            if let plot = item.plot {
                PlotDetailView(item: item, plot: plot, session: session).id(item.id)
            }
        case .folder:
            EmptyView()
        }
    }

    private var actions: [PillAction] {
        var actions: [PillAction] = []
        if let session, item.kind == .text || item.kind == .sticky {
            if session.editingItemID == item.id {
                actions.append(
                    PillAction(
                        title: String(localized: "Concluir", comment: "Botão que termina a edição da nota"), symbol: "checkmark",
                        shortcut: KeyboardShortcut(.return, modifiers: .command)
                    ) {
                        session.finishEditing()
                    })
            } else if session.canEdit {
                actions.append(
                    PillAction(
                        title: String(localized: "Editar", comment: "Botão que começa a editar a nota"), symbol: "pencil",
                        shortcut: KeyboardShortcut("e", modifiers: .command)
                    ) {
                        session.beginEditing(item.id)
                    })
            }
            if session.draftNeedingCopyItemIDs.contains(item.id) {
                actions.append(
                    PillAction(
                        title: String(localized: "Copiar rascunho", comment: "Botão que copia o rascunho da nota"), symbol: "doc.on.doc"
                    ) {
                        guard let text = session.draftTextToCopy(for: item.id) else { return }
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    })
            }
        }
        // As ações de Lembretes exigem um cartão associado a este Mac.
        if let session, item.kind == .reminder, let reminder = item.reminder, !reminder.isDetached {
            actions.append(
                PillAction(
                    title: reminder.isCompleted
                        ? String(localized: "Reabrir", comment: "Botão do lembrete concluído: voltar a deixá-lo pendente")
                        : String(localized: "Marcar como concluído", comment: "Botão do lembrete pendente"),
                    symbol: reminder.isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle"
                ) {
                    Task { await session.toggleReminder(item.id) }
                })
            actions.append(
                PillAction(
                    title: String(
                        localized: "Abrir o app Lembretes",
                        comment: "Botão que abre o app Lembretes da Apple, sem selecionar um lembrete."),
                    symbol: "arrow.up.forward.app"
                ) {
                    session.openReminder(item.id)
                })
        }
        actions.append(
            PillAction(title: String(localized: "Copiar", comment: "Botão que copia o cartão"), symbol: "square.on.square") {
                PasteboardExporter.copy(item, from: model)
            })
        if [.text, .sticky, .checklist].contains(item.kind) {
            actions.append(
                PillAction(
                    title: String(localized: "Compartilhar…"),
                    symbol: "square.and.arrow.up"
                ) {
                    NotesSharing().share(item, model: model, from: nil)
                })
        }
        if let url = model.fileURL(for: item) {
            actions.append(
                PillAction(
                    title: String(localized: "Abrir no app padrão", comment: "Botão que abre o arquivo no app que o Mac usa para ele"),
                    symbol: "arrow.up.forward.app"
                ) {
                    NSWorkspace.shared.open(url)
                })
        }
        if let url = item.browserURL {
            actions.append(
                PillAction(title: String(localized: "Abrir no navegador", comment: "Botão que abre o link no navegador"), symbol: "safari")
                {
                    NSWorkspace.shared.open(url)
                })
        }
        actions.append(
            PillAction(title: String(localized: "Apagar", comment: "Botão que apaga o cartão"), symbol: "trash", role: .destructive) {
                isConfirmingDelete = true
            })
        return actions
    }
}

/// Informa ao zoom a escala em que a coluna do texto ocupa a largura útil. Fica num modificador próprio para que a medida da
/// página (que muda a cada 8 pt ao redimensionar a janela) refaça só ele, e não o corpo inteiro da página.
private struct TextFitScaleReporter: ViewModifier {
    let kind: ItemKind
    let zoom: DetailZoomController?
    @Environment(\.readingLayout) private var layout

    func body(content: Content) -> some View {
        content.onChange(of: layout.fitTextScale(for: kind), initial: true) { _, scale in zoom?.updateTextFitScale(scale) }
    }
}

/// As etiquetas do cartão na página, no alto dela, sobre o conteúdo: todas, quebrando linha, na cor de cada uma.
/// Clicar numa cápsula abre o editor de etiquetas.
private struct DetailTagsRow: View {
    let tags: [String]
    /// O espaço livre à esquerda, para o botão Voltar (`DetailZoomController.tagsLeadingReserve`).
    let leadingReserve: CGFloat
    /// O espaço livre à direita, para a pílula de zoom (`DetailZoomController.tagsTrailingReserve`).
    let trailingReserve: CGFloat
    var onEdit: () -> Void
    @Environment(\.tagColors) private var tagColors

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags, id: \.self) { name in
                Button(action: onEdit) {
                    TagCapsule(name: name, color: tagColors.color(for: name), isCompact: false)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
        }
        // Abaixo da barra da janela e alinhada à mesma altura de Voltar (à esquerda) e da pílula de zoom (à direita), sem empurrar o conteúdo.
        .padding(.leading, leadingReserve)
        .padding(.trailing, trailingReserve)
        .padding(.top, 66)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Texto no RÓTULO de um elemento só; o clique fica nas cápsulas (escondidas da leitura, que já tem o rótulo).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CardAccessibilityValue.tagsText(tags))
        .accessibilityIdentifier("detail-tags")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onEdit)
        .accessibilityAction(named: "Editar etiquetas", onEdit)
    }
}

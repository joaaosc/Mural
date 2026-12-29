import MuralKit
import SwiftUI

/// Barra de criação no centro inferior: card de texto, sticker, texto livre, pasta, lembretes, calendário, fotos, links e arquivos
/// (nesta ordem) e o botão "Apps…" com a lista dos apps da Apple, as formas de pôr conteúdo no mural (ou na pasta aberta) sem colar.
///
/// Mesmo desenho do grupo de filtros da barra superior: um vidro estático por
/// trás de botões sem borda, com ícone e nome.
struct CreationBar: View {
    var onNewNote: () -> Void
    var onNewSticky: () -> Void
    var onNewFreeText: (() -> Void)? = nil
    /// `nil` quando não dá para criar pasta ali (por exemplo, no último nível de pastas).
    var onNewFolder: (() -> Void)? = nil
    var onAddFiles: () -> Void
    var onAddLinks: () -> Void = {}
    var onAddPhotos: () -> Void = {}
    var onAddReminders: () -> Void = {}
    var onAddCalendar: () -> Void = {}
    var onAddFromApp: (AppleApp) -> Void = { _ in }
    var catalog: AppleAppCatalog = .shared

    @State private var isAppsPresented = false
    /// O app escolhido no popover: a folha só abre depois que ele fecha, para não competir com a transição dele.
    @State private var pendingApp: AppleApp?

    var body: some View {
        // Nunca um `Menu` nem rolagem: sem espaço, os botões perdem o título e ficam só com o ícone.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                actionButtons
                appsButton.labelStyle(.titleAndIcon)
            }
            .labelStyle(.titleAndIcon)

            HStack(spacing: 2) {
                actionButtons
                appsButton
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(CreationBarButtonStyle())
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .onChange(of: isAppsPresented) { _, presented in
            guard !presented, let app = pendingApp else { return }
            pendingApp = nil
            onAddFromApp(app)
        }
    }

    private var appsButton: some View {
        Group {
            Divider().frame(height: 16)
            Button("Apps…", systemImage: "square.grid.2x2") { isAppsPresented.toggle() }
                // O popover nasce do próprio botão (HIG › Popovers). Só a forma à mostra do `ViewThatFits` fica montada (medido:
                // a outra não recebe `onAppear`), então não há dois popovers; trocar de forma com ele aberto o refaz no botão novo.
                .popover(isPresented: $isAppsPresented, arrowEdge: .top) {
                    AppSourcesPopover(catalog: catalog) { app in
                        pendingApp = app
                        isAppsPresented = false
                    }
                }
                .accessibilityIdentifier("create-apps-button")
                .help("Adicionar de um app da Apple: Atalhos, Gravador, Mapas, Livros, Contatos ou Tempo")
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        Button(ItemKind.text.creationTitle, systemImage: ItemKind.text.creationSymbol, action: onNewNote)
            .accessibilityIdentifier("create-note-button")
            .help("Nova nota (⇧⌘N)")
        Button(ItemKind.sticky.creationTitle, systemImage: ItemKind.sticky.creationSymbol, action: onNewSticky)
            .help("Nova nota adesiva (⌥⌘N)")
        if let onNewFreeText {
            Button("Texto livre", systemImage: "text.aligncenter", action: onNewFreeText)
                .help("Novo texto livre")
        }
        if let onNewFolder {
            Button(ItemKind.folder.creationTitle, systemImage: ItemKind.folder.creationSymbol, action: onNewFolder)
                .help("Nova pasta de cartões (⌃⌘N)")
        }
        Button("Lembretes…", systemImage: "checklist.checked", action: onAddReminders)
            .accessibilityIdentifier("create-reminders-button")
            .help("Adicionar lembretes do app Lembretes")
        Button("Calendário…", systemImage: AppleApp.calendar.symbol, action: onAddCalendar)
            .accessibilityIdentifier("create-calendar-button")
            .help(AppleApp.calendar.helpText)
        Button("Fotos…", systemImage: "photo.on.rectangle", action: onAddPhotos)
            .accessibilityLabel("Adicionar fotos e vídeos do app Fotos")
            .accessibilityIdentifier("photos-import-button")
            .help("Adicionar fotos e vídeos do app Fotos")
        Button("Links…", systemImage: "link.badge.plus", action: onAddLinks)
            .accessibilityLabel("Adicionar links")
            .accessibilityIdentifier("create-links-button")
            .help("Adicionar vários links de uma vez")
        Button("Arquivos…", systemImage: "paperclip", action: onAddFiles)
            .help("Adicionar arquivos (⇧⌘I) — ou cole com ⌘V")
    }
}

#if DEBUG
#Preview {
    CreationBar(onNewNote: {}, onNewSticky: {}, onNewFolder: {}, onAddFiles: {})
        .padding(40)
        .background { PreviewBackdrop() }
}
#endif

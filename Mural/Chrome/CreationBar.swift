import MuralKit
import SwiftUI

/// Barra de criação no centro inferior: card de texto, sticker, texto livre, pasta, lembretes, calendário, fotos e arquivos (nesta
/// ordem) e o botão "Apps…" com a lista dos apps da Apple, as formas de pôr conteúdo no mural (ou na pasta aberta) sem colar.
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
        // Âncora fora do `ViewThatFits` (que monta as duas formas): sobrevive à troca de forma com o popover aberto.
        .overlay(alignment: .trailing) {
            Color.clear
                .frame(width: 36, height: 1)
                .popover(isPresented: $isAppsPresented, arrowEdge: .top) {
                    AppSourcesPopover(catalog: catalog) { app in
                        pendingApp = app
                        isAppsPresented = false
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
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
                .accessibilityIdentifier("create-apps-button")
                .help("Adicionar de um app da Apple: Notas, Atalhos, Gravador, Mapas, Calendário ou Tempo")
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        Button(ItemKind.text.creationTitle, systemImage: ItemKind.text.creationSymbol, action: onNewNote)
            .help("Novo card de texto (⇧⌘N)")
        Button(ItemKind.sticky.creationTitle, systemImage: ItemKind.sticky.creationSymbol, action: onNewSticky)
            .help("Novo sticker (⌥⌘N)")
        if let onNewFreeText {
            Button("Texto livre", systemImage: "text.aligncenter", action: onNewFreeText)
                .help("Novo texto livre")
        }
        if let onNewFolder {
            Button(ItemKind.folder.creationTitle, systemImage: ItemKind.folder.creationSymbol, action: onNewFolder)
                .help("Nova pasta (⌃⌘N)")
        }
        Button("Lembretes…", systemImage: "checklist.checked", action: onAddReminders)
            .help("Adicionar lembretes do app Lembretes")
        Button("Calendário…", systemImage: AppleApp.calendar.symbol, action: onAddCalendar)
            .accessibilityIdentifier("create-calendar-button")
            .help(AppleApp.calendar.helpText)
        Button("Fotos…", systemImage: "photo.on.rectangle", action: onAddPhotos)
            .accessibilityLabel("Adicionar fotos e vídeos do app Fotos")
            .accessibilityIdentifier("photos-import-button")
            .help("Adicionar fotos e vídeos do app Fotos")
        Button("Arquivos…", systemImage: "paperclip", action: onAddFiles)
            .help("Adicionar arquivos (⇧⌘I) — ou cole com ⌘V")
    }
}

#Preview {
    CreationBar(onNewNote: {}, onNewSticky: {}, onNewFolder: {}, onAddFiles: {})
        .padding(40)
        .background { PreviewBackdrop() }
}

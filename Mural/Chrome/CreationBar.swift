import MuralKit
import SwiftUI

/// Barra de criação no centro inferior: card de texto, sticker, texto livre, pasta, lembretes, fotos e arquivos (nesta
/// ordem), as formas de pôr conteúdo no mural (ou na pasta aberta) sem colar.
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
    var onAddAppLink: (AppLinkApp) -> Void = { _ in }
    var onAddAudio: () -> Void = {}
    var catalog: AppleAppCatalog = .shared

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                actionButtons
            }
            .labelStyle(.titleAndIcon)

            HStack(spacing: 2) {
                actionButtons
            }
            .labelStyle(.iconOnly)

            // Nunca um `Menu`: ele tira os botões da árvore de acessibilidade. Sem espaço, a barra rola.
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    actionButtons
                }
                .labelStyle(.iconOnly)
            }
            .scrollClipDisabled()
            .scrollIndicators(.automatic)
            .scrollBounceBehavior(.basedOnSize)
            // Sem isto o `ScrollView` ocupa toda a largura oferecida e estica a cápsula além dos botões.
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(CreationBarButtonStyle())
        .padding(4)
        .glassEffect(.regular, in: .capsule)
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
        Button("Fotos…", systemImage: "photo.on.rectangle", action: onAddPhotos)
            .accessibilityLabel("Adicionar fotos e vídeos do app Fotos")
            .accessibilityIdentifier("photos-import-button")
            .help("Adicionar fotos e vídeos do app Fotos")
        Button("Arquivos…", systemImage: "paperclip", action: onAddFiles)
            .help("Adicionar arquivos (⇧⌘I) — ou cole com ⌘V")
        Divider().frame(height: 16)
        ForEach(AppleApp.allCases) { app in
            appButton(app)
        }
    }

    private func appButton(_ app: AppleApp) -> some View {
        let installed = catalog.isInstalled(app)
        let name = catalog.displayName(for: app)
        return Button {
            if let linkApp = app.appLinkApp { onAddAppLink(linkApp) } else { onAddAudio() }
        } label: {
            Label {
                Text(name)
            } icon: {
                if let icon = catalog.icon(for: app) {
                    Image(nsImage: icon)
                } else {
                    Image(systemName: app.fallbackSymbol).foregroundStyle(app.tint)
                }
            }
        }
        .disabled(!installed)
        .accessibilityIdentifier("create-app-\(app.rawValue)")
        .help(installed ? app.helpText : "\(name) não está instalado neste Mac")
    }
}

#Preview {
    CreationBar(onNewNote: {}, onNewSticky: {}, onNewFolder: {}, onAddFiles: {})
        .padding(40)
        .background { PreviewBackdrop() }
}

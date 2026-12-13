import MuralKit
import SwiftUI

/// A galeria de murais para colar o documento do editor como nota.
///
/// ←/→ e Home/End trocam de mural, letras procuram pelo nome, Return abre o título opcional da nota e Esc fecha.
/// Depois de colar, a janela mostra "Colado em …"
/// por um segundo e fecha; o editor continua aberto com o texto. Fechar nunca pergunta nada; com o texto do Editor do Buvard, fechar
/// sem colar avisa o auxiliar (`PasteDestinationModel.galleryDidClose()`).
struct PasteDestinationView: View {
    let model: PasteDestinationModel
    /// Abre a janela dos murais pedindo um mural novo; `nil` esconde o botão do vazio.
    var onNewBoard: (() -> Void)?

    /// Quanto "Colado em …" fica à vista antes de a janela fechar. Nos testes de interface é mais longo, porque a leitura da tela
    /// pelo teste é lenta e perderia a frase.
    static let confirmationPause: Duration = LaunchConfiguration.isUITesting ? .seconds(5) : .seconds(1)

    @Environment(\.dismissWindow) private var dismissWindow
    @FocusState private var hasFocus: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let error = model.loadError {
                ContentUnavailableView(
                    "Não foi possível ler os murais", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if model.isLoaded && model.entries.isEmpty {
                ContentUnavailableView {
                    Label("Nenhum mural ainda", systemImage: "rectangle.on.rectangle")
                } description: {
                    Text("Crie um mural para colar o texto nele.")
                } actions: {
                    if let onNewBoard {
                        Button("Novo mural…") {
                            onNewBoard()
                            close()
                        }
                    }
                }
            } else {
                GalleryPane(
                    entries: model.entries, selection: model.selection, covers: model.covers.images, select: { model.select($0) })
                Divider()
                PasteDestinationFooter(
                    canPaste: model.canPaste, status: model.status, warning: model.warning,
                    requestPaste: model.requestPaste, close: close)
            }
        }
        .frame(
            minWidth: 480, idealWidth: PasteDestinationWindow.size.width, maxWidth: .infinity,
            minHeight: 360, idealHeight: PasteDestinationWindow.size.height, maxHeight: .infinity
        )
        .focusable()
        .focused($hasFocus)
        .defaultFocus($hasFocus, true)
        .focusEffectDisabled()
        .onAppear { hasFocus = true }
        // Fechar a janela (Esc, o botão, ⌘W ou o fim do colar) tira da galeria o texto que veio do Editor do Buvard.
        .onDisappear { model.galleryDidClose() }
        .onKeyPress(.leftArrow, phases: [.down, .repeat]) { _ in step(-1) }
        .onKeyPress(.rightArrow, phases: [.down, .repeat]) { _ in step(1) }
        .onKeyPress(.home) {
            model.selectFirst()
            return .handled
        }
        .onKeyPress(.end) {
            model.selectLast()
            return .handled
        }
        .onKeyPress(.return, phases: .down) { _ in
            model.requestPaste()
            return .handled
        }
        .onKeyPress(characters: .alphanumerics, phases: .down) { press in
            guard press.modifiers.subtracting([.shift, .capsLock]).isEmpty else { return .ignored }
            model.type(press.characters)
            return .handled
        }
        .onExitCommand(perform: close)
        .navigationTitle("Colar no Mural")
        .sheet(isPresented: Binding(get: { model.titleDraft != nil }, set: { if !$0 { model.cancelTitle() } })) {
            PasteTitleSheet(
                title: Binding(get: { model.titleDraft ?? "" }, set: { model.editTitle($0) }),
                boardName: model.selectedEntry?.manifest.name ?? "", cancel: model.cancelTitle, confirm: model.confirmTitle)
        }
        // Fechada a folha, o teclado volta às setas da galeria.
        .onChange(of: model.titleDraft == nil) { _, isClosed in if isClosed { hasFocus = true } }
        .task { await model.load() }
        .task(id: model.status) {
            guard case .pasted = model.status else { return }
            do { try await Task.sleep(for: Self.confirmationPause) } catch { return }
            guard !Task.isCancelled else { return }
            close()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(PasteDestinationWindow.accessibilityIdentifier)
    }

    private func close() {
        dismissWindow(id: PasteDestinationWindow.sceneID)
    }

    private func step(_ offset: Int) -> KeyPress.Result {
        model.move(by: offset)
        return .handled
    }

}

#if DEBUG
private struct PasteDestinationSample: View {
    private static let entries = ["Casa", "Obra", "Compras", "Viagem"].map { name in
        let id = BoardID()
        return BoardLibraryEntry(manifest: BoardManifest(id: id, name: name), route: .saved(id))
    }

    var body: some View {
        VStack(spacing: 0) {
            GalleryPane(entries: Self.entries, selection: 1, covers: [:], select: { _ in })
            Divider()
            PasteDestinationFooter(canPaste: true, status: .idle, warning: nil, requestPaste: {}, close: {})
        }
        .frame(
            minWidth: 480, idealWidth: PasteDestinationWindow.size.width, maxWidth: .infinity,
            minHeight: 360, idealHeight: PasteDestinationWindow.size.height, maxHeight: .infinity)
    }
}

#Preview("Colar no mural, claro") {
    PasteDestinationSample().preferredColorScheme(.light)
}

#Preview("Colar no mural, escuro") {
    PasteDestinationSample().preferredColorScheme(.dark)
}
#endif

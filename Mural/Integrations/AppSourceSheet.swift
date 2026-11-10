import MuralKit
import SwiftUI

/// O pedido de uma folha de app. O destino (pasta e ponto do mural) é o de quando a folha abriu, como `beginFileImport` faz (o Gravador devolve este ponto a ele): a
/// navegação pode mudar enquanto a folha está aberta, e o cartão não pode ir parar em outro lugar.
struct AppSourceRequest: Identifiable {
    let id = UUID()
    let app: AppleApp
    let folderID: UUID?
    let anchor: BoardPoint?
}

/// Roteador das folhas de entrada: cada app da Apple abre a sua. Vive numa view própria para não pesar no `body` do `RootView`.
struct AppSourceSheet: View {
    let request: AppSourceRequest
    let session: BoardWindowSession
    /// O Gravador pede o painel de arquivos; ele só pode abrir depois que esta folha fecha.
    let onChooseAudioFile: () -> Void

    var body: some View {
        switch request.app {
        case .calendar:
            CalendarEventPickerSheet(session: session, folderID: request.folderID, anchor: request.anchor)
        case .voiceMemos:
            VoiceMemoSheet(session: session, request: request, onChooseFile: onChooseAudioFile)
        case .maps, .weather:
            PlaceSearchSheet(session: session, request: request)
        case .shortcuts:
            ShortcutPickerSheet(session: session, request: request)
        case .books:
            BookSearchSheet(
                onAdd: { session.addBook($0, into: request.folderID, at: request.anchor) }, provider: LaunchConfiguration.bookSearch(),
                artwork: LaunchConfiguration.musicArtworkFetcher())
        case .notes, .contacts:
            // Notas não é oferecido; Contatos abre o painel de arquivos direto, sem folha (`BoardWindowSession.beginContactImport`).
            EmptyView()
        }
    }
}

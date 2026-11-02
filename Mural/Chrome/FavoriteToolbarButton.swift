import SwiftUI

/// O coração da barra da janela: marca ou desmarca como favorito o mural da aba ativa (o mesmo favorito da barra lateral).
struct FavoriteToolbarButton: View {
    let tabs: MuralTabs

    var body: some View {
        // Com a galeria na frente o mural da aba está escondido: o coração não age nele.
        let boardID = tabs.hasVisibleBoard ? tabs.selected?.boardID : nil
        let organization = tabs.organization
        let isFavorite = boardID.map { organization?.isFavorite($0) ?? false } ?? false
        // Antes de o índice carregar, ou com ele só para leitura, o coração mostraria "não favorito" e a gravação seria perdida.
        let canToggle = boardID != nil && organization?.isLoaded == true && organization?.isReadOnly == false
        Button("Favorito", systemImage: isFavorite ? "heart.fill" : "heart") {
            guard let boardID, let organization else { return }
            Task { await organization.toggleFavorite(boardID) }
        }
        .disabled(!canToggle)
        .help(isFavorite ? "Tirar dos favoritos" : "Adicionar aos favoritos")
        // O rótulo não muda com o estado: o VoiceOver diz "Favorito, Sim" ou "Favorito, Não".
        .accessibilityValue(isFavorite ? "Sim" : "Não")
        .accessibilityIdentifier("toolbar-favorite")
    }
}

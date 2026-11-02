import SwiftUI

/// O coração da barra da janela: marca ou desmarca como favorito o mural da aba ativa (o mesmo favorito da barra lateral).
struct FavoriteToolbarButton: View {
    let tabs: MuralTabs

    var body: some View {
        let boardID = tabs.selected?.boardID
        let organization = tabs.organization
        let isFavorite = boardID.map { organization?.isFavorite($0) ?? false } ?? false
        Button(
            isFavorite ? "Desfavoritar" : "Favoritar",
            systemImage: isFavorite ? "heart.fill" : "heart"
        ) {
            guard let boardID, let organization else { return }
            Task { await organization.toggleFavorite(boardID) }
        }
        .disabled(boardID == nil || organization == nil)
        .help(isFavorite ? "Tirar dos favoritos" : "Adicionar aos favoritos")
        .accessibilityValue(isFavorite ? "Favorito" : "Não favorito")
        .accessibilityIdentifier("toolbar-favorite")
    }
}

import Foundation
import MuralKit

/// O que a barra da janela e o menu fazem igual: o mesmo estado e a mesma regra de "habilitado" para os dois, para um botão e o
/// comando equivalente não discordarem (`WindowToolbar.menuEquivalents` diz qual comando espelha qual botão).
extension MuralTabs {
    // MARK: Favorito

    /// O mural à vista, se é favorito e se dá para trocar. Com a galeria na frente o mural da aba está escondido: o coração não
    /// age nele.
    var favoriteState: (boardID: BoardID?, isFavorite: Bool, canToggle: Bool) {
        let boardID = hasVisibleBoard ? selected?.boardID : nil
        let organization = self.organization
        let isFavorite = boardID.map { organization?.isFavorite($0) ?? false } ?? false
        // Antes de o índice carregar, ou com ele só para leitura, a gravação seria perdida.
        let canToggle = boardID != nil && organization?.isLoaded == true && organization?.isReadOnly == false
        return (boardID, isFavorite, canToggle)
    }

    func toggleSelectedFavorite() {
        let state = favoriteState
        guard state.canToggle, let boardID = state.boardID, let organization else { return }
        Task { await organization.toggleFavorite(boardID) }
    }

    // MARK: Tema e informações

    /// O estado de visualização só aceita gravação depois que o mural terminou de restaurar a posição.
    var canShowTheme: Bool {
        selected?.session.restorationPhase == .ready && hasVisibleBoard
    }

    var canShowInfo: Bool {
        selected?.session.model != nil && hasVisibleBoard
    }

    // MARK: Galeria

    /// Ligado quando a galeria está à mostra naquele formato (sem abas ela fica sempre). `stored` é o formato guardado; quem
    /// chama de uma view o lê de um `@AppStorage`, para a view acompanhar a mudança.
    func isGalleryShown(as layout: BoardGalleryLayout, stored: BoardGalleryLayout) -> Bool {
        (tabs.isEmpty || showsGallery) && stored == layout
    }

    /// O formato guardado; o padrão (grade) vale enquanto a pessoa não escolheu nada.
    static var storedGalleryLayout: BoardGalleryLayout {
        AppearancePreferences.appDefaults.string(forKey: BoardGalleryLayout.storageKey).flatMap(BoardGalleryLayout.init(rawValue:)) ?? .grid
    }

    /// Ligar troca o formato e mostra a galeria; desligar volta ao mural da aba.
    func toggleGallery(_ layout: BoardGalleryLayout) {
        if isGalleryShown(as: layout, stored: Self.storedGalleryLayout) {
            setGalleryShown(false)
        } else {
            AppearancePreferences.appDefaults.set(layout.rawValue, forKey: BoardGalleryLayout.storageKey)
            setGalleryShown(true)
        }
    }
}

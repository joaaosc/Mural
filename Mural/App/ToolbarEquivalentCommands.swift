import MuralEditorKit
import SwiftUI

/// Os comandos do menu Visualizar que espelham botões da barra da janela e ainda não tinham um (tema, galeria em grade e em
/// lista, aparência); `WindowToolbar.menuEquivalents` lista o comando de cada botão. Ficam num grupo à parte, e não em
/// `MuralCommands`, porque só chamam o estado e as ações que a barra já usa (`MuralTabs+Toolbar`): o menu e o botão valem e se
/// desabilitam pela mesma regra. Os do menu Arquivo (favorito, informações) estão em `MuralCommands`, junto dos vizinhos.
struct ToolbarEquivalentCommands: Commands {
    let tabs: MuralTabs

    /// O formato guardado da galeria, lido aqui para o menu acompanhar a mudança (a barra grava a mesma chave).
    @AppStorage(BoardGalleryLayout.storageKey, store: AppearancePreferences.appDefaults) private var galleryLayout = BoardGalleryLayout.grid
    @AppStorage(AppAppearance.storageKey, store: AppearancePreferences.store) private var appearance = AppAppearance.automatic

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Section {
                Button("Tema do Mural…") { tabs.windowToolbar?.showTheme(nil) }
                    .disabled(!tabs.canShowTheme)
                galleryToggle("Galeria em Grade", layout: .grid)
                galleryToggle("Galeria em Lista", layout: .list)
                Menu("Aparência") {
                    Picker("Aparência", selection: Binding(get: { appearance }, set: AppearancePreferences.choose)) {
                        ForEach(AppAppearance.allCases) { option in
                            Label(option.title, systemImage: option.symbolName).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                }
            }
        }
    }

    private func galleryToggle(_ title: LocalizedStringKey, layout: BoardGalleryLayout) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { tabs.isGalleryShown(as: layout, stored: galleryLayout) },
                set: { _ in tabs.toggleGallery(layout) }))
    }
}

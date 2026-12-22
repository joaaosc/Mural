import MuralKit
import SwiftUI

/// Submenu "Tamanho" do menu de contexto de um post-it ou de um texto livre solto no mural: os tamanhos predefinidos
/// pelo domínio (`BoardLayout.stickyPresetSides`, `BoardLayout.freeTextPresetSizes`) e a volta ao tamanho padrão. É a alternativa
/// ao arrasto do canto, que não se faz pelo teclado nem pela leitura de tela.
struct BoardSizeMenu: View {
    /// Tamanhos das predefinições, do menor ao maior. Os nomes (`names`) seguem a mesma ordem.
    let sizes: [BoardSize]
    /// Se o elemento já está no tamanho padrão: então "Tamanho padrão" fica desligado.
    let isStandard: Bool
    /// Ícone do título do submenu, para os menus em que os outros itens também têm ícone.
    var systemImage: String? = nil
    /// Recebe o tamanho escolhido; `nil` devolve o elemento ao tamanho padrão.
    var onSelect: (BoardSize?) -> Void

    /// No arquivo, nil representa 120 pt. O comando restaura o tamanho de criação atual.
    init(stickySize: BoardSize?, onSelect: @escaping (BoardSize) -> Void) {
        self.init(
            sizes: BoardLayout.stickyPresetSides.map { BoardSize(width: $0, height: $0) },
            isStandard: stickySize == BoardLayout.newStickySize,
            onSelect: { onSelect($0 ?? BoardLayout.newStickySize) })
    }

    init(sizes: [BoardSize], isStandard: Bool, systemImage: String? = nil, onSelect: @escaping (BoardSize?) -> Void) {
        self.sizes = sizes
        self.isStandard = isStandard
        self.systemImage = systemImage
        self.onSelect = onSelect
    }

    var body: some View {
        Menu {
            ForEach(Array(sizes.enumerated()), id: \.offset) { index, size in
                Button(Self.name(at: index, width: size.width)) {
                    onSelect(size)
                }
            }
            Divider()
            Button("Tamanho padrão") { onSelect(nil) }
                .disabled(isStandard)
        } label: {
            if let systemImage {
                Label("Tamanho", systemImage: systemImage)
            } else {
                Text("Tamanho")
            }
        }
    }

    /// Uma predefinição a mais no domínio, sem nome aqui, aparece pelo lado em vez de sumir.
    private static func name(at index: Int, width: Double) -> String {
        switch index {
        case 0: String(localized: "Pequeno", comment: "Tamanho predefinido de um item, no menu Tamanho")
        case 1: String(localized: "Médio", comment: "Tamanho predefinido de um item, no menu Tamanho")
        case 2: String(localized: "Grande", comment: "Tamanho predefinido de um item, no menu Tamanho")
        case 3: String(localized: "Muito grande", comment: "Tamanho predefinido de um item, no menu Tamanho")
        default: "\(Int(width)) pt"
        }
    }
}

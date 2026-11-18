import MuralKit
import SwiftUI

extension EnvironmentValues {
    /// Pasta das imagens e dos ícones de prévia dos links do mural aberto; `nil` fora de uma janela de mural.
    @Entry var linkPreviewFiles: LinkPreviewFiles? = nil

    /// Os comandos da janela do mural (exportar nota). Um objeto estável: o menu do cartão não é refeito quando a sessão muda.
    @Entry var boardActions: FocusedBoardActions? = nil
}

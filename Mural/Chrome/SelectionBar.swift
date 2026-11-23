import MuralKit
import SwiftUI

/// Barra do seletor, no lugar da barra de criação enquanto a seleção está aberta: quantos
/// cartões estão marcados, as cores, Apagar… e Cancelar. Compacta: só a contagem tem texto;
/// Apagar e Cancelar mostram o ícone, com o nome na dica e na leitura de tela.
struct SelectionBar: View {
    let count: Int
    /// Dá a cor (ou tira, com `nil`) aos cartões marcados.
    var onColor: (TagColor?) -> Void = { _ in }
    /// Exporta as notas marcadas como Markdown; `nil` (sem nota exportável na seleção) esconde o botão.
    var onExportMarkdown: (() -> Void)?
    var onDelete: () -> Void
    var onCancel: () -> Void

    private static let dotSize: CGFloat = 10
    /// Com "Diferenciar sem cor" a bolinha cresce para caber o símbolo da cor.
    private static let symbolDotSize: CGFloat = 14

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    /// Área de clique de cada bolinha (o desenho continua com `dotSize`): mínimo de 24×28 pt.
    private static let hitWidth: CGFloat = 24
    private static let hitHeight: CGFloat = 28

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .font(.callout)
                .bold()
                .monospacedDigit()
                .contentTransition(.numericText())
                .padding(.leading, 10)
                .padding(.trailing, 4)
            colorButtons
            if let onExportMarkdown {
                Button("Exportar Markdown", systemImage: "text.document", action: onExportMarkdown)
                    .help("Exportar as notas marcadas como Markdown")
                    .accessibilityIdentifier("selection-export-markdown")
            }
            Button("Apagar…", systemImage: "trash", role: .destructive, action: onDelete)
                .foregroundStyle(count == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.red))
                .disabled(count == 0)
                .help("Apagar os cartões marcados (⌫)")
            Button("Cancelar", systemImage: "xmark", action: onCancel)
                .help("Desmarcar tudo (Esc)")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(CreationBarButtonStyle(horizontalPadding: 8))
        // O mesmo recuo da barra de criar: trocar de uma para a outra não faz a barra pular.
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selection-bar")
    }

    /// As mesmas sete cores do menu do cartão, direto na barra: um clique pinta todos os marcados, e o
    /// último botão tira a cor.
    private var colorButtons: some View {
        HStack(spacing: 0) {
            ForEach(TagColor.allCases) { color in
                Button {
                    onColor(color)
                } label: {
                    Circle()
                        .fill(color.color)
                        .overlay {
                            if differentiateWithoutColor {
                                Image(systemName: color.symbolName)
                                    .font(.system(size: 8, weight: .bold))
                                    .glyphColor(on: color.color)
                            }
                        }
                        .frame(
                            width: differentiateWithoutColor ? Self.symbolDotSize : Self.dotSize,
                            height: differentiateWithoutColor ? Self.symbolDotSize : Self.dotSize
                        )
                        .frame(width: Self.hitWidth, height: Self.hitHeight)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(color.displayName)
                .accessibilityLabel(color.displayName)
            }
            Button {
                onColor(nil)
            } label: {
                Image(systemName: "circle.slash")
                    .font(.system(size: Self.dotSize + 1))
                    .foregroundStyle(.secondary)
                    .frame(width: Self.hitWidth, height: Self.hitHeight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Remover cor")
            .accessibilityLabel("Remover cor")
        }
        .padding(.horizontal, 4)
        .opacity(count == 0 ? 0.4 : 1)
        .disabled(count == 0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cor dos marcados")
        .accessibilityIdentifier("selection-color")
    }

    private var title: String {
        switch count {
        case 0: "Marque cartões"
        case 1: "1 selecionado"
        default: "\(count) selecionados"
        }
    }
}

#Preview {
    VStack(spacing: 20) {
        SelectionBar(count: 0, onDelete: {}, onCancel: {})
        SelectionBar(count: 3, onExportMarkdown: {}, onDelete: {}, onCancel: {})
    }
    .padding(40)
    .background { PreviewBackdrop() }
}

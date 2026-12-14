import MuralKit
import SwiftUI

/// Barra do seletor, no lugar da barra de criação enquanto a seleção está aberta: quantos
/// cartões estão marcados, as cores, Apagar… e Cancelar. Compacta: só a contagem tem texto;
/// Apagar e Cancelar mostram o ícone, com o nome na dica e na leitura de tela.
struct SelectionBar: View {
    let count: Int
    /// Dá a cor (ou tira, com `nil`) aos cartões marcados.
    var onColor: (TagColor?) -> Void = { _ in }
    /// A janela, para o botão de exportar ler sozinho as notas marcadas (`SelectionExportButton`); `nil` nas prévias, sem o botão.
    var session: BoardWindowSession?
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
            if let session { SelectionExportButton(session: session) }
            Button("Apagar…", systemImage: "trash", role: .destructive, action: onDelete)
                .foregroundStyle(count == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                .disabled(count == 0)
                .help("Apagar os cartões marcados (⌫)")
            Button("Cancelar", systemImage: "xmark", action: onCancel)
                .help("Desmarcar tudo (Esc)")
                .accessibilityIdentifier("selection-cancel")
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
        case 0: String(localized: "Marque cartões", comment: "Instrução quando nenhum cartão está marcado")
        default:
            String(localized: "\(count) selecionados", comment: "Quantidade de cartões marcados; one 1 selecionado, other N selecionados")
        }
    }
}

/// O botão "Exportar Markdown", que só aparece com nota exportável marcada. É uma view-folha porque as notas exportáveis dependem da
/// posição dos cartões marcados: lidas na raiz da janela, arrastá-los refaria a tela inteira a cada passo.
private struct SelectionExportButton: View {
    let session: BoardWindowSession

    var body: some View {
        let targets = session.noteExportTargetIDs
        if !targets.isEmpty {
            Button("Exportar Markdown", systemImage: "text.document") { session.exportNotes(targets) }
                .help("Exportar as notas marcadas como Markdown")
                .accessibilityIdentifier("selection-export-markdown")
        }
    }
}

#if DEBUG
#Preview {
    VStack(spacing: 20) {
        SelectionBar(count: 0, onDelete: {}, onCancel: {})
        SelectionBar(count: 3, onDelete: {}, onCancel: {})
    }
    .padding(40)
    .background { PreviewBackdrop() }
}
#endif

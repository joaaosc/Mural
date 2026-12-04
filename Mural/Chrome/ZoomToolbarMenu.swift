import SwiftUI

/// Zoom da barra da janela, como no Keynote, no Pages e no Freeform: um botão com a porcentagem atual que abre um menu
/// com os comandos de zoom e alguns valores prontos. Lê o controlador da aba ativa (a barra da janela fica fora do caminho
/// do foco, e o valor de foco da cena não chega até ela); sem mural na frente, ou com uma página ou pasta aberta por
/// cima, fica desabilitado e continua mostrando o zoom real.
struct ZoomToolbarMenu: View {
    /// Valores prontos do menu, em porcentagem.
    static let presets = [50, 75, 100, 125, 150, 200]

    let tabs: MuralTabs

    /// O controlador do mural da aba ativa, mesmo com o menu desabilitado: o número mostrado é sempre o zoom real.
    private var controller: CanvasZoomController? { tabs.selected?.session.zoom }

    /// O zoom só pode mudar com o mural pronto e na frente: sem aba, ainda restaurando a posição, ou com uma página ou
    /// pasta aberta por cima, o menu mostra o zoom e não responde.
    private var isEnabled: Bool { Self.isEnabled(in: tabs) }

    /// A mesma regra vale para a cópia do menu na barra (modo só texto e menu »), que não é uma view.
    static func isEnabled(in tabs: MuralTabs) -> Bool {
        guard let session = tabs.selected?.session else { return false }
        return session.restorationPhase == .ready && session.zoom.isInteractive
    }

    private var percent: Int { Int(((controller?.displayedZoom ?? 1) * 100).rounded()) }

    /// A seta do rótulo, pequena e levantada um pouco para ficar no meio dos algarismos.
    private var chevron: Text {
        Text(Image(systemName: "chevron.down")).font(.system(size: 8, weight: .semibold)).baselineOffset(1.5)
    }

    /// Porcentagem escrita como o sistema da pessoa escreve (em português do Brasil, "100%", sem espaço). Os itens e o valor de
    /// acessibilidade usam este texto; o rótulo o completa com espaço de algarismo (`labelPercentText`).
    static func percentText(_ percent: Int) -> String {
        (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    /// A porcentagem do rótulo da cápsula, completada à esquerda com espaço de algarismo (U+2007) até três algarismos ("77%" vira
    /// " 77%"): na fonte de algarismos fixos do rótulo ele mede o mesmo que um algarismo, e a cápsula não muda de largura de 40 %
    /// a 250 %. Só o rótulo usa isto; o valor de acessibilidade e os itens do menu ficam com `percentText`, sem o espaço.
    static func labelPercentText(_ percent: Int) -> String {
        let text = percentText(percent)
        let digits = text.filter(\.isNumber).count
        return String(repeating: "\u{2007}", count: max(0, 3 - digits)) + text
    }

    var body: some View {
        Menu {
            Button("Aproximar") { controller?.zoomIn() }
                .accessibilityIdentifier("zoom-in")
            Button("Afastar") { controller?.zoomOut() }
                .accessibilityIdentifier("zoom-out")
            Button("Tamanho Real") { controller?.actualSize() }
                .accessibilityIdentifier("zoom-actual")
            Button("Ajustar à Janela") { controller?.fitToWindow() }
                .accessibilityIdentifier("zoom-fit")
            Divider()
            ForEach(Self.presets, id: \.self) { preset in
                Button(Self.percentText(preset)) { controller?.setZoom(CGFloat(preset) / 100) }
                    // Abaixo do mínimo do mural o zoom não chega: o item fica desabilitado em vez de parar em outro valor.
                    .disabled(Self.isBelowMinimum(preset, minimum: controller?.minimumZoom))
                    .accessibilityIdentifier("zoom-\(preset)")
            }
        } label: {
            // A porcentagem e a seta, numa cápsula própria (um rótulo de texto não se mistura aos ícones, HIG); o nome do item na
            // paleta de personalização vem da barra ("Zoom"). Na barra o rótulo de um `Menu` vira o título de um botão do AppKit:
            // `HStack`, `padding` e `contentShape` não valem (a seta ia para antes do texto) e um texto invisível não reserva
            // largura. Por isso o rótulo é um `Text` só, com a seta embutida e um espaço em cada ponta: a folga fica igual dos
            // dois lados (o do fim é menor, porque o símbolo da seta já tem folga própria) e a cápsula inteira é o botão. A seta
            // do próprio menu fica escondida.
            // A largura é fixa: a porcentagem sai completada com espaço de algarismo até 3 algarismos (`labelPercentText`) e a fonte
            // tem algarismos de largura igual. Tem de ser a FONTE: o `Text.monospacedDigit()` não chega ao título do botão do AppKit
            // e os algarismos saíam proporcionais (a cápsula variava de 64 a 67 pt entre 40 % e 250 %).
            // shortcut: a folga vem de espaços no texto; trocar por um NSMenuToolbarItem com título (margem e largura do AppKit)
            // se a barra pedir mais controle.
            Text("\u{2002}\(Self.labelPercentText(percent)) \(chevron)\u{2004}")
                .font(.body.monospacedDigit())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.borderless)
        .fixedSize()
        .disabled(!isEnabled)
        .help("Zoom do mural")
        .accessibilityLabel("Zoom")
        .accessibilityValue(Self.percentText(percent))
        .accessibilityIdentifier("toolbar-zoom")
    }

    /// `true` se o valor pronto (em porcentagem) fica abaixo do menor zoom que o mural aceita agora. A comparação é em
    /// porcentagem inteira, como o número mostrado, com uma tolerância de 0,001 ponto percentual: um mínimo de
    /// 1,0000000000000002 (resto de ponto flutuante) não pode desabilitar o 100%.
    static func isBelowMinimum(_ preset: Int, minimum: CGFloat?) -> Bool {
        guard let minimum else { return false }
        return preset < Int((minimum * 100 - 0.001).rounded(.up))
    }
}

import MuralKit
import SwiftUI

/// As ligações do mural, por baixo dos cartões e em pontos do mural (o zoom do canvas as amplia junto, como os cartões).
///
/// Todas as linhas saem num `Canvas` só (`ConnectorCanvas`), do tamanho da parte da região visível que elas ocupam e em pontos da
/// tela, como a tinta. Por cima dele, cada ligação à vista ganha uma área de clique transparente do formato do traço engrossado
/// (`ConnectorHitTarget`), com o menu e o elemento de acessibilidade dela. Com o VoiceOver ou o Controle por Botão ligados, todas
/// ganham a área, para a pessoa chegar a qualquer uma, como os cartões fora da tela; com outro cliente de acessibilidade, só as à
/// vista, como os cartões inteiros (`CanvasAccessibilityMode`).
struct ConnectorLayer: View {
    let lines: [ConnectorGeometry.Line]
    /// O recorte visível do mural (`renderViewport`), em pontos do mural: só muda quando a rolagem sai da faixa de folga.
    let viewport: CGRect
    let zoom: CGFloat
    let actions: ConnectorActions?
    /// O título de um cartão do mural, para o nome da ligação na leitura de tela.
    let title: (UUID) -> String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityEnabled) private var accessibilityEnabled
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled

    var body: some View {
        if !lines.isEmpty, let region = InkRenderCache.region(around: viewport) {
            let visible = lines.filter { $0.segment.bounds.insetBy(dx: -Self.reach, dy: -Self.reach).intersects(region) }
            ZStack(alignment: .topLeading) {
                if let rect = Self.drawnRect(of: visible, in: region) {
                    ConnectorCanvas(
                        lines: visible, selectedID: actions?.selectedID, rect: rect, zoom: zoom, colorScheme: colorScheme
                    )
                    .equatable()
                }
                if let actions {
                    let mode = CanvasAccessibilityMode(
                        accessibilityEnabled: accessibilityEnabled, voiceOver: voiceOverEnabled, switchControl: switchControlEnabled)
                    ForEach(mode == .everything ? lines : visible) { line in
                        ConnectorHitTarget(
                            line: line, label: Self.accessibilityLabel(for: line.connector, title: title),
                            isSelected: line.id == actions.selectedID, actions: actions)
                    }
                }
            }
        }
    }

    /// Quanto o desenho de uma linha passa do trecho dela: a ponta de seta, a espessura e a área de clique.
    static let reach: CGFloat = ConnectorGeometry.headLength

    /// A parte da região que as linhas ocupam, arredondada para pontos inteiros do mural; `nil` sem linha à vista.
    private static func drawnRect(of lines: [ConnectorGeometry.Line], in region: CGRect) -> CGRect? {
        var bounds = CGRect.null
        for line in lines { bounds = bounds.union(line.segment.bounds) }
        guard !bounds.isNull else { return nil }
        let clipped = bounds.insetBy(dx: -reach, dy: -reach).intersection(region)
        guard !clipped.isNull, !clipped.isEmpty else { return nil }
        return clipped.integral
    }

    /// O nome da ligação na leitura de tela: "Ligação de A para B" quando ela aponta de um cartão para o outro, "Ligação entre A e
    /// B" quando não tem seta ou tem nas duas pontas (aí não há sentido para dizer).
    static func accessibilityLabel(for connector: BoardConnector, title: (UUID) -> String) -> String {
        let from = displayTitle(title(connector.from))
        let to = displayTitle(title(connector.to))
        return connector.head == .end
            ? String(
                localized: "Ligação de \(from) para \(to)",
                comment: "Rótulo falado de uma ligação com seta. Os valores são os títulos dos dois cartões.")
            : String(
                localized: "Ligação entre \(from) e \(to)",
                comment: "Rótulo falado de uma ligação sem seta ou com seta nas duas pontas. Os valores são os títulos dos dois cartões.")
    }

    private static func displayTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "cartão sem título", comment: "Fala: o cartão da ligação não tem título") : trimmed
    }
}

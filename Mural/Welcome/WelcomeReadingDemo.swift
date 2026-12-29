import MuralKit
import SwiftUI

/// Página 3: a página de leitura real (`NotePageContent`) em sangria total, com o dobramento de parágrafos (`StretchText`)
/// ativo para a pessoa clicar e recolher/expandir na hora, mais a pílula flutuante em Liquid Glass para ajustar a escala do
/// texto e ver a coluna acompanhar (`ReadingLayout.noteWidth(scale:)`).
///
/// Simplificado em relação à página do cartão: sem sessão (posição de leitura e escolhas não são gravadas) e a escala fica só
/// nesta demonstração, sem mexer em `detailTextScale`.
struct WelcomeReadingDemo: View {
    @State private var zoom = 1.0
    @State private var foldsParagraphs = true
    @State private var size = CGSize(width: 760, height: 360)
    @State private var note = Self.makeNote()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private static let steps = [1.0, 1.25, 1.5, 1.75, 2.0]
    /// Quanto a página de exemplo é menor que uma página de verdade: o texto e a coluna se encolhem juntos.
    private static let miniature = 0.78

    private static func makeNote() -> BoardItem {
        BoardItem(
            kind: .text,
            title: String(
                localized: "Uma tarde no ateliê",
                comment: "Título da nota longa de exemplo na demonstração de leitura das boas-vindas"),
            text: String(
                localized: """
                    A tarde começou devagar. Abri as janelas, separei as tintas e deixei o rádio baixo, só para ter companhia. \
                    Quando o trabalho é longo, o começo importa: um bom começo diz ao resto do dia que não há pressa.

                    ## O que ficou combinado

                    - Terminar o estudo de cores até sexta
                    - Revisar a planta com a equipe
                    - Escolher a luminária da sala

                    Na primeira conversa, a ideia era simples: uma casa que acompanhasse a luz do dia. De manhã, tons claros e frios; \
                    no fim da tarde, madeira e terracota. Cada cômodo ganhou uma cor principal e uma de apoio, e nenhuma brigava com as outras.

                    > Uma casa boa não grita. Ela espera você chegar.

                    O orçamento fechou na terça. Qualquer mudança daqui para a frente entra como aditivo, por escrito, com data. \
                    Foi o único ponto em que todos concordaram de imediato.
                    """,
                comment:
                    "Corpo em Markdown da nota longa de exemplo na demonstração de leitura das boas-vindas; preservar os marcadores ##, - e >"
            ))
    }

    var body: some View {
        // A mesma conta da página de verdade, feita sobre a página "grande" que a miniatura representa.
        let layout = ReadingLayout(
            pageSize: CGSize(width: size.width / Self.miniature, height: size.height / Self.miniature))
        let column = layout.noteWidth(scale: zoom) * Self.miniature
        ScrollView {
            NotePageContent(item: note, model: nil, session: nil)
                .frame(maxWidth: column, alignment: .leading)
                .padding(.horizontal, 40)
                .padding(.top, 38)
                .padding(.bottom, 96)
                .frame(maxWidth: .infinity)
        }
        .environment(\.detailTextScale, zoom * Self.miniature)
        .environment(\.foldsNoteParagraphs, foldsParagraphs)
        .discreetScrollIndicators()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { WelcomeReadingBackdrop() }
        .overlay { WelcomeStageBlend(height: 88).allowsHitTesting(false) }
        .overlay(alignment: .bottom) {
            readingBar
                .padding(.bottom, 14)
        }
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            size = $0
        }
    }

    /// Barra flutuante em Liquid Glass: alterna o dobramento de parágrafos e ajusta a escala do texto/coluna.
    private var readingBar: some View {
        let canZoomOut = zoom > Self.steps[0]
        let canZoomIn = zoom < Self.steps[Self.steps.count - 1]
        let disabledOpacity = contrast == .increased ? 0.5 : 0.35
        return HStack(spacing: 4) {
            WelcomeGlassSegmentButton(
                title: "Parágrafos",
                systemImage: foldsParagraphs ? "rectangle.compress.vertical" : "rectangle.expand.vertical",
                isSelected: foldsParagraphs,
                accessibilityIdentifier: "welcome-reading-fold"
            ) {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                    foldsParagraphs.toggle()
                }
            }
            .help("Mostrar ou ocultar setas para recolher parágrafos")

            Divider().frame(height: 14).padding(.horizontal, 2)

            HStack(spacing: 2) {
                Button("Diminuir o texto", systemImage: "textformat.size.smaller") { step(by: -1) }
                    .disabled(!canZoomOut)
                    .opacity(canZoomOut ? 1 : disabledOpacity)
                    .frame(width: 28, height: 28)
                    .contentShape(.circle)
                    .help("Diminuir o texto")
                    .accessibilityIdentifier("welcome-reading-zoom-out")
                Text(zoom, format: .percent.precision(.fractionLength(0)))
                    .font(.callout.monospacedDigit())
                    .frame(minWidth: 44)
                Button("Aumentar o texto", systemImage: "textformat.size.larger") { step(by: 1) }
                    .disabled(!canZoomIn)
                    .opacity(canZoomIn ? 1 : disabledOpacity)
                    .frame(width: 28, height: 28)
                    .contentShape(.circle)
                    .help("Aumentar o texto")
                    .accessibilityIdentifier("welcome-reading-zoom-in")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Tamanho do texto")
            .accessibilityIdentifier("welcome-reading-zoom")
        }
        .welcomeGlassPill(accessibilityIdentifier: "welcome-reading-controls")
    }

    private func step(by offset: Int) {
        guard let current = Self.steps.firstIndex(of: zoom) else { return }
        let next = min(max(current + offset, 0), Self.steps.count - 1)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { zoom = Self.steps[next] }
    }
}

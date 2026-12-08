import MuralKit
import SwiftUI

/// A página de leitura em miniatura: a nota longa é a página de verdade (`NotePageContent`, com o texto dobrado que abre no lugar),
/// numa coluna cuja largura vem da mesma regra do app (`ReadingLayout.noteWidth(scale:)`). O controle muda a escala do texto, e a
/// coluna cresce junto.
///
/// Simplificado em relação à página do cartão: sem sessão (a posição de leitura e os parágrafos abertos não são guardados) e com a
/// escala só desta demonstração, que não mexe na preferência de leitura da pessoa (`DetailZoomController` grava `detailTextScale`).
struct WelcomeReadingDemo: View {
    @State private var zoom = 1.0
    @State private var size = CGSize(width: 696, height: 296)
    @State private var note = Self.makeNote()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let steps = [1.0, 1.25, 1.5, 1.75, 2.0]
    /// Quanto a página de exemplo é menor que uma página de verdade: o texto e a coluna se encolhem juntos.
    private static let miniature = 0.75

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
                .padding(.horizontal, 28)
                .padding(.top, 28)
                .padding(.bottom, 72)
                .frame(maxWidth: .infinity)
        }
        .environment(\.detailTextScale, zoom * Self.miniature)
        .discreetScrollIndicators()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator) }
        .overlay(alignment: .bottom) { zoomControl.padding(.bottom, 12) }
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            size = $0
        }
    }

    private var zoomControl: some View {
        HStack(spacing: 2) {
            Button("Diminuir o texto", systemImage: "textformat.size.smaller") { step(by: -1) }
                .disabled(zoom <= Self.steps[0])
            Text(zoom, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
                .frame(minWidth: 44)
            Button("Aumentar o texto", systemImage: "textformat.size.larger") { step(by: 1) }
                .disabled(zoom >= Self.steps[Self.steps.count - 1])
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.background, in: .capsule)
        .overlay { Capsule().strokeBorder(.separator) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tamanho do texto")
        .accessibilityIdentifier("welcome-reading-zoom")
    }

    private func step(by offset: Int) {
        guard let current = Self.steps.firstIndex(of: zoom) else { return }
        let next = min(max(current + offset, 0), Self.steps.count - 1)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { zoom = Self.steps[next] }
    }
}

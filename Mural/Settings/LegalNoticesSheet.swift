import SwiftUI

/// Folha com avisos legais e atribuições de licenças abertas e serviços integrados (Apple Weather Anexo 8 §2.2,
/// GeoNames CC BY 4.0 e SwiftMath MIT).
struct LegalNoticesSheet: View {
    @Environment(\.dismiss) private var dismiss

    private static let geoNamesURL = URL(string: "https://www.geonames.org/")!
    private static let ccBy4URL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!
    private static let swiftMathURL = URL(string: "https://github.com/mgriebling/SwiftMath")!

    /// Textos integrais exigidos pela cláusula de redistribuição das licenças MIT (SwiftMath / MathChat) e GUST (fontes matemáticas).
    private static let swiftMathLicenseText = """
        SwiftMath — MIT License
        Copyright (c) 2023 Computer Inspirations

        MathChat (mathFonts.bundle) — The MIT License (MIT)
        Copyright (c) 2013 MathChat

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software \
        and associated documentation files (the "Software"), to deal in the Software without restriction, \
        including without limitation the rights to use, copy, modify, merge, publish, distribute, \
        sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is \
        furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or \
        substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING \
        BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND \
        NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, \
        DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
        OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

        GUST Font License (Latin Modern Math, TeX Gyre Termes Math)
        Distributed under the conditions of the LaTeX Project Public License, version 1.3c or later \
        (https://www.gust.org.pl/fonts/licenses/GUST-FONT-LICENSE.txt). Bundled mathematical fonts in \
        SwiftMath remain subject to their respective open font licenses (GUST/LPPL and SIL OFL 1.1).
        """

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Avisos Legais")
                    .font(.headline)
                Spacer()
                Button("Concluir") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section(
                        title: String(localized: "Apple Weather (WeatherKit)", comment: "Seção de avisos legais sobre WeatherKit")
                    ) {
                        Text(
                            "As previsões meteorológicas são fornecidas pelo serviço Apple Weather. Os dados exibidos têm caráter informativo e podem variar conforme as condições reais."
                        )
                        .font(.callout)
                        // Aviso contratual literal exigido pelo Anexo 8 §2.2 do Apple Developer Program License Agreement.
                        Text(
                            "YOUR USE OF THIS REAL TIME WEATHER GUIDANCE APPLICATION OR WEBSITE IS AT YOUR SOLE RISK. WEATHER DATA MAY NOT BE ACCURATE. Apple Weather Data may vary from actual conditions due to variable factors, such as signal issues and geopolitical events, that can affect the accuracy of Apple Weather Data."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    }

                    Divider()

                    section(
                        title: String(localized: "GeoNames (CC BY 4.0)", comment: "Seção de avisos legais sobre GeoNames")
                    ) {
                        Text(
                            "A lista offline de cidades usada nos cartões do Tempo inclui dados derivados do conjunto cities15000 do GeoNames (filtrados e indexados localmente), sob licença Creative Commons Attribution 4.0 International (CC BY 4.0)."
                        )
                        .font(.callout)
                        HStack(spacing: 14) {
                            Link("GeoNames", destination: Self.geoNamesURL)
                            Link("Licença CC BY 4.0", destination: Self.ccBy4URL)
                        }
                        .font(.callout)
                    }

                    Divider()

                    section(
                        title: String(localized: "SwiftMath (MIT)", comment: "Seção de avisos legais sobre SwiftMath")
                    ) {
                        Text(
                            "A renderização offline de fórmulas matemáticas LaTeX nas notas e na exportação usa a biblioteca SwiftMath (Copyright © 2023 Computer Inspirations), distribuída sob a licença MIT."
                        )
                        .font(.callout)
                        Link("SwiftMath", destination: Self.swiftMathURL)
                            .font(.callout)
                        DisclosureGroup(
                            String(
                                localized: "Texto das licenças (MIT e GUST)",
                                comment: "Botão nos Avisos Legais para exibir as licenças MIT e GUST do SwiftMath")
                        ) {
                            Text(verbatim: Self.swiftMathLicenseText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .padding(.top, 6)
                        }
                        .font(.callout)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 460, idealWidth: 500, maxWidth: 640, minHeight: 360, idealHeight: 420, maxHeight: 560)
        .presentationSizing(.fitted)
    }

    @ViewBuilder
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            content()
        }
    }
}

#if DEBUG
#Preview("Avisos Legais") {
    LegalNoticesSheet()
}
#endif

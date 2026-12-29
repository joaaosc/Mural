import SwiftUI

/// Folha com avisos legais e atribuições de licenças abertas e serviços integrados (Apple Weather Anexo 8 §2.2,
/// GeoNames CC BY 4.0, Open Library CC0 e SwiftMath MIT).
struct LegalNoticesSheet: View {
    @Environment(\.dismiss) private var dismiss

    private static let geoNamesURL = URL(string: "https://www.geonames.org/")!
    private static let ccBy4URL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!
    private static let openLibraryURL = URL(string: "https://openlibrary.org/")!
    private static let swiftMathURL = URL(string: "https://github.com/mgriebling/SwiftMath")!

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
                        title: String(localized: "Open Library (CC0)", comment: "Seção de avisos legais sobre Open Library")
                    ) {
                        Text(
                            "A busca bibliográfica de livros consulta metadados abertos da Open Library (Internet Archive), disponibilizados sob dedicação ao domínio público CC0."
                        )
                        .font(.callout)
                        Link("Open Library", destination: Self.openLibraryURL)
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

import Foundation
import MuralSearch

extension SearchField {
    /// Onde o termo apareceu, em frase corrida ("no texto", "na legenda"), para a linha de resultado dizer por que ela veio.
    var foundDescription: String {
        switch self {
        case .title: String(localized: "no título", comment: "Resultado de busca: onde o termo foi achado: no título do cartão")
        case .text: String(localized: "no texto", comment: "Resultado de busca: onde o termo foi achado: no texto de uma nota")
        case .caption: String(localized: "na legenda", comment: "Resultado de busca: onde o termo foi achado: na legenda de um cartão")
        case .label, .tags:
            String(localized: "na etiqueta", comment: "Resultado de busca: onde o termo foi achado: numa etiqueta do cartão")
        case .checklist: String(localized: "na lista", comment: "Resultado de busca: onde o termo foi achado: numa lista de tarefas")
        case .link: String(localized: "no link", comment: "Resultado de busca: onde o termo foi achado: no endereço ou título de um link")
        case .reminder: String(localized: "no lembrete", comment: "Resultado de busca: onde o termo foi achado: no texto de um lembrete")
        case .music: String(localized: "na música", comment: "Resultado de busca: onde o termo foi achado: no nome de uma música")
        case .contact: String(localized: "no contato", comment: "Resultado de busca: onde o termo foi achado: nos dados de um contato")
        case .fileReference:
            String(localized: "no arquivo", comment: "Resultado de busca: onde o termo foi achado: no nome de um arquivo referenciado")
        case .appLink:
            String(
                localized: "no cartão de app",
                comment: "Resultado de busca: onde o termo foi achado: num cartão que abre um app ou item de app")
        case .table:
            String(localized: "na tabela", comment: "Resultado de busca: onde o termo foi achado: numa célula ou coluna de uma tabela")
        case .plot:
            String(localized: "na função", comment: "Resultado de busca: onde o termo foi achado: nas contas de um cartão de função")
        case .embedded:
            String(
                localized: "no cartão embutido", comment: "Resultado de busca: onde o termo foi achado: num cartão embutido dentro de outro"
            )
        case .imageText: String(localized: "no texto da imagem")
        case .documentText:
            String(
                localized: "no texto do documento",
                comment: "Resultado de busca: onde o termo foi achado: no texto de dentro de um PDF ou livro")
        }
    }
}

extension SearchLocation {
    /// A página do PDF (pelo rótulo que o documento dá a ela) ou o capítulo do EPUB (pelo título do sumário, ou pela posição
    /// quando o livro não o traz).
    var foundDescription: String {
        switch kind {
        case .pdf:
            String(localized: "página \(label)", comment: "Resultado de busca num PDF: o valor é o rótulo da página (geralmente o número)")
        case .image: SearchField.imageText.foundDescription
        case .epub:
            label.isEmpty
                ? String(
                    localized: "capítulo \(index + 1)",
                    comment: "Resultado de busca num livro EPUB sem título de capítulo: o valor é o número do capítulo")
                : String(localized: "capítulo “\(label)”", comment: "Resultado de busca num livro EPUB: o valor é o título do capítulo")
        }
    }
}

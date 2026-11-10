import MuralSearch

extension SearchField {
    /// Onde o termo apareceu, em português corrido ("no texto", "na legenda"), para a linha de resultado dizer por que ela veio.
    var foundDescription: String {
        switch self {
        case .title: "no título"
        case .text: "no texto"
        case .caption: "na legenda"
        case .label, .tags: "na etiqueta"
        case .checklist: "na lista"
        case .link: "no link"
        case .reminder: "no lembrete"
        case .music: "na música"
        case .contact: "no contato"
        case .fileReference: "no arquivo"
        case .appLink: "no cartão de app"
        case .embedded: "no cartão embutido"
        case .documentText: "no texto do documento"
        }
    }
}

extension SearchLocation {
    /// A página do PDF (pelo rótulo que o documento dá a ela) ou o capítulo do EPUB (pelo título do sumário, ou pela posição
    /// quando o livro não o traz).
    var foundDescription: String {
        switch kind {
        case .pdf: "página \(label)"
        case .epub: label.isEmpty ? "capítulo \(index + 1)" : "capítulo “\(label)”"
        }
    }
}

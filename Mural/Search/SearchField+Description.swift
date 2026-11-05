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
        }
    }
}

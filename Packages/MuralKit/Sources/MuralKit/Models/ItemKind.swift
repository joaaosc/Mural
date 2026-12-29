/// Tipo de conteúdo que um cartão do mural representa.
public enum ItemKind: String, Codable, Sendable, CaseIterable {
    /// Fotografia ou ilustração (jpeg, png, heic...).
    case image
    /// Arquivo de vídeo (mov, mp4...).
    case video
    /// Arquivo de áudio (m4a, mp3, wav...), por exemplo uma gravação do Gravador. Segue o caminho do vídeo: o arquivo é copiado.
    case audio
    /// Nota de texto longa (txt, md ou texto colado).
    case text
    /// Documento PDF.
    case pdf
    /// Livro em EPUB, copiado para a pasta de itens como um arquivo só (`Items/<UUID>.epub`).
    case book
    /// Lista de itens marcáveis, organizada em seções.
    case checklist
    /// Post-it: texto curto sobre fundo colorido.
    case sticky
    /// Endereço da web, com prévia buscada da própria página.
    case link
    /// Lembrete do app Lembretes, guardado como o último estado conhecido.
    case reminder
    /// Álbum, faixa, playlist ou estação do Apple Music, guardado como o último estado conhecido.
    case music
    /// Pessoa ou empresa, lida de um vCard copiado, guardada como o último estado conhecido.
    case contact
    /// Referência a um arquivo ou pasta do Mac, sem cópia (`BoardItem.fileReference`). O marcador de acesso da sandbox só vale
    /// neste Mac: em outro, o cartão aparece como "não encontrado".
    case fileReference
    /// Cartão de um app da Apple (Notas, Atalhos, Mapas, Calendário, Tempo): o link que o app deu e o último estado conhecido
    /// (`BoardItem.appLink`).
    case appLink
    /// Tabela copiada do Excel, do Numbers ou de um arquivo, mostrada também como gráfico (`BoardItem.table`).
    case table
    /// Gráfico de funções digitadas, como `a*sin(b*x)`, com controles para os valores (`BoardItem.plot`).
    case plot
    /// Pasta que agrupa outros cartões (uma coleção).
    case folder

    /// Indica se o cartão guarda um arquivo copiado para a pasta de itens.
    public var storesFile: Bool {
        switch self {
        case .image, .video, .audio, .pdf, .book: true
        case .text, .checklist, .sticky, .link, .reminder, .music, .contact, .fileReference, .appLink, .table, .plot, .folder: false
        }
    }

    /// Símbolo do tipo nos botões de criar e no desenho do mural para o Finder.
    public var creationSymbol: String {
        switch self {
        case .text: "text.document"
        case .sticky: "square.text.square"
        case .checklist: "checklist"
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .pdf: "richtext.page"
        case .book: "richtext.page"
        case .folder: "folder"
        case .link: "link"
        case .reminder: "checklist.checked"
        case .music: "music.note"
        case .contact: "person.crop.circle"
        case .fileReference: "document"
        case .appLink: "app"
        case .table: "tablecells"
        case .plot: "function"
        }
    }
}

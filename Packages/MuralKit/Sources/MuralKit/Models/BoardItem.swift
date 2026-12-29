import Foundation

/// Um cartão do mural. O mesmo tipo serve para pastas e para os cartões dentro delas.
public struct BoardItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: ItemKind
    public var title: String
    /// Verdadeiro quando a pessoa deu o título (foto e vídeo só mostram o título assim; o automático vem do nome do arquivo).
    public var titleSetByUser = false
    public var createdAt: Date
    /// Pasta (coleção) a que o cartão pertence; `nil` quando está solto no mural.
    public var parentID: UUID?
    /// Posição no mural (usada só quando `parentID == nil`).
    public var position: BoardPoint
    /// Nome do arquivo dentro da pasta de itens, para tipos que guardam arquivo.
    public var fileName: String?
    /// Corpo de texto para notas e post-its. Legendas ficam em `caption`.
    public var text: String?
    /// Legenda persistente separada do corpo. Em murais antigos, o texto de uma
    /// imagem é migrado para este campo ao decodificar.
    public var caption: String?
    /// Conteúdo da lista, quando `kind == .checklist`.
    public var checklist: ChecklistDocument?
    public var stickyColor: StickyColor?
    /// Metadados lidos do arquivo de imagem.
    public var imageMetadata: ImageMetadata?
    /// Etiqueta curta exibida no canto da coleção (por exemplo, "CLIENT 001").
    public var tag: String?
    /// Frases curtas escolhidas para o texto dobrável (corpo da nota ou abertura da lista).
    public var keySentences: KeySentenceRecord?
    /// Endereço e prévia da página, quando `kind == .link`.
    public var link: LinkInfo? {
        get { kindData?.values.link }
        set { kindValues.link = newValue }
    }
    /// Último estado conhecido do lembrete, quando `kind == .reminder`. Murais antigos não têm o campo.
    public var reminder: ReminderSnapshot? {
        get { kindData?.values.reminder }
        set { kindValues.reminder = newValue }
    }
    /// Último estado conhecido do item do Apple Music, quando `kind == .music`. Murais antigos não têm o campo.
    public var music: MusicSnapshot? {
        get { kindData?.values.music }
        set { kindValues.music = newValue }
    }
    /// Último estado conhecido da pessoa ou empresa, quando `kind == .contact`. Murais anteriores à versão 14 não têm o campo.
    public var contact: ContactSnapshot? {
        get { kindData?.values.contact }
        set { kindValues.contact = newValue }
    }
    /// O arquivo ou a pasta do Mac que o cartão aponta, quando `kind == .fileReference`; murais anteriores à versão 18 não têm o campo.
    public var fileReference: FileReferenceInfo? {
        get { kindData?.values.fileReference }
        set { kindValues.fileReference = newValue }
    }
    /// O link e o último estado conhecido do item do app da Apple, quando `kind == .appLink`; murais anteriores à versão 18 não têm o
    /// campo.
    public var appLink: AppLinkSnapshot? {
        get { kindData?.values.appLink }
        set { kindValues.appLink = newValue }
    }
    /// Os dados e o gráfico, quando `kind == .table`; murais anteriores à versão 24 não têm o campo.
    public var table: TableSnapshot? {
        get { kindData?.values.table }
        set { kindValues.table = newValue }
    }
    /// As funções e os controles, quando `kind == .plot`; murais anteriores à versão 25 não têm o campo.
    public var plot: PlotSnapshot? {
        get { kindData?.values.plot }
        set { kindValues.plot = newValue }
    }
    /// Cor escolhida pela pessoa no menu do cartão, como as tags do Finder.
    public var colorTag: TagColor?
    /// Etiquetas com nome, como as tags do Finder: várias por cartão ou pasta, na forma de `TagName.normalize`. A cor de cada nome
    /// fica na organização local da biblioteca (`LibraryOrganization.tagColors`), e não aqui, para a mesma etiqueta ter uma cor só
    /// em todos os cartões. Murais anteriores à versão 16 não têm o campo.
    public var tags: [String]
    /// Trechos marcados pela pessoa, quando `kind == .pdf`, na forma de `PDFHighlight.normalize(_:)`. Murais anteriores à versão 19
    /// não têm o campo.
    public var highlights: [PDFHighlight]
    /// Imagens coladas no corpo, quando `kind == .text`. Murais antigos não têm o campo.
    public var attachments: [NoteAttachment]?
    /// Lugar livre do post-it dentro da pasta, depois que a pessoa o arrastou lá: canto superior esquerdo, com `x` a partir
    /// do meio da pasta e `y` a partir do topo. `nil` deixa o cartão nas colunas da pasta. Murais antigos não têm o campo.
    public var folderPosition: BoardPoint?
    /// Tamanho que a pessoa escolheu para o cartão solto no mural; `nil` usa o padrão do tipo (`BoardLayout.cardSize(for:)`).
    /// Quem muda de tamanho: `BoardLayout.isResizable` e `BoardLayout.supportsSizeSteps`. Dentro de uma pasta o campo é ignorado, porque a pasta
    /// usa o próprio layout, mas continua guardado para quando o post-it voltar ao mural. Murais antigos não têm o campo.
    public var size: BoardSize?
    /// Os dados que só um tipo de cartão usa (link, lembrete, música, contato, arquivo, app, tabela), fora da linha do cartão. Guardados
    /// direto no valor, somavam ~1 KB em TODO cartão (1 384 bytes por cartão, contra ~370 assim), e a lista do mural, o cache da
    /// raiz e cada cópia feita ao editar pagavam isso por cartão. A caixa é imutável: mudar um campo troca a caixa, então as cópias
    /// do cartão continuam valores independentes. `nil` quando os sete campos estão vazios.
    private var kindData: KindData?

    private var kindValues: KindValues {
        get { kindData?.values ?? KindValues() }
        set { kindData = KindData(newValue) }
    }

    public init(
        id: UUID = UUID(),
        kind: ItemKind,
        title: String,
        createdAt: Date = .now,
        parentID: UUID? = nil,
        position: BoardPoint = .zero,
        fileName: String? = nil,
        text: String? = nil,
        caption: String? = nil,
        checklist: ChecklistDocument? = nil,
        stickyColor: StickyColor? = nil,
        imageMetadata: ImageMetadata? = nil,
        tag: String? = nil,
        keySentences: KeySentenceRecord? = nil,
        link: LinkInfo? = nil,
        reminder: ReminderSnapshot? = nil,
        music: MusicSnapshot? = nil,
        contact: ContactSnapshot? = nil,
        fileReference: FileReferenceInfo? = nil,
        appLink: AppLinkSnapshot? = nil,
        table: TableSnapshot? = nil,
        plot: PlotSnapshot? = nil,
        colorTag: TagColor? = nil,
        tags: [String] = [],
        highlights: [PDFHighlight] = [],
        attachments: [NoteAttachment]? = nil,
        folderPosition: BoardPoint? = nil,
        size: BoardSize? = nil,
        titleSetByUser: Bool = false
    ) {
        self.titleSetByUser = titleSetByUser
        self.id = id
        self.kind = kind
        self.title = title
        self.createdAt = createdAt
        self.parentID = parentID
        self.position = position
        self.fileName = fileName
        self.text = text
        self.caption = caption
        self.checklist = checklist
        self.stickyColor = stickyColor
        self.imageMetadata = imageMetadata
        self.tag = tag
        self.keySentences = keySentences
        self.kindData = KindData(
            KindValues(
                link: link, reminder: reminder, music: music, contact: contact, fileReference: fileReference, appLink: appLink,
                table: table, plot: plot))
        self.colorTag = colorTag
        self.tags = tags
        self.highlights = highlights
        self.attachments = attachments
        self.folderPosition = folderPosition
        self.size = size
    }
}

extension BoardItem {
    /// Os campos de `KindData`, como valor.
    struct KindValues: Hashable, Sendable {
        var link: LinkInfo?
        var reminder: ReminderSnapshot?
        var music: MusicSnapshot?
        var contact: ContactSnapshot?
        var fileReference: FileReferenceInfo?
        var appLink: AppLinkSnapshot?
        var table: TableSnapshot?
        var plot: PlotSnapshot?
    }

    /// Caixa imutável de `KindValues`; compara e espalha pelo conteúdo, para o cartão ser igual com caixas diferentes.
    final class KindData: Hashable, Sendable {
        let values: KindValues

        /// `nil` para os oito campos vazios: os cartões comuns não alocam caixa nenhuma.
        init?(_ values: KindValues) {
            guard values != KindValues() else { return nil }
            self.values = values
        }

        static func == (lhs: KindData, rhs: KindData) -> Bool { lhs === rhs || lhs.values == rhs.values }

        func hash(into hasher: inout Hasher) { hasher.combine(values) }
    }
}

extension BoardItem {
    private enum CodingKeys: String, CodingKey {
        case id, kind, title, createdAt, parentID, position, fileName, text, caption
        case checklist, stickyColor, imageMetadata, tag, keySentences, link, reminder, music, contact, fileReference, appLink
        case table, plot, colorTag, tags, highlights, attachments, folderPosition, size, titleSetByUser
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(ItemKind.self, forKey: .kind)
        let legacyText = try container.decodeIfPresent(String.self, forKey: .text)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            kind: kind,
            title: try container.decode(String.self, forKey: .title),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            parentID: try container.decodeIfPresent(UUID.self, forKey: .parentID),
            position: try container.decodeIfPresent(BoardPoint.self, forKey: .position) ?? .zero,
            fileName: try container.decodeIfPresent(String.self, forKey: .fileName),
            text: kind == .image ? nil : legacyText,
            caption: try container.decodeIfPresent(String.self, forKey: .caption)
                ?? (kind == .image ? legacyText : nil),
            checklist: try container.decodeIfPresent(ChecklistDocument.self, forKey: .checklist),
            stickyColor: try container.decodeIfPresent(StickyColor.self, forKey: .stickyColor),
            imageMetadata: try container.decodeIfPresent(ImageMetadata.self, forKey: .imageMetadata),
            tag: try container.decodeIfPresent(String.self, forKey: .tag),
            keySentences: try container.decodeIfPresent(KeySentenceRecord.self, forKey: .keySentences),
            link: try container.decodeIfPresent(LinkInfo.self, forKey: .link),
            reminder: try container.decodeIfPresent(ReminderSnapshot.self, forKey: .reminder),
            music: try container.decodeIfPresent(MusicSnapshot.self, forKey: .music),
            contact: try container.decodeIfPresent(ContactSnapshot.self, forKey: .contact),
            fileReference: try container.decodeIfPresent(FileReferenceInfo.self, forKey: .fileReference),
            appLink: try container.decodeIfPresent(AppLinkSnapshot.self, forKey: .appLink),
            table: try container.decodeIfPresent(TableSnapshot.self, forKey: .table),
            plot: try container.decodeIfPresent(PlotSnapshot.self, forKey: .plot),
            colorTag: try container.decodeIfPresent(TagColor.self, forKey: .colorTag),
            tags: try container.decodeIfPresent([String].self, forKey: .tags) ?? [],
            highlights: try container.decodeIfPresent(PDFHighlightList.self, forKey: .highlights)?.highlights ?? [],
            attachments: try container.decodeIfPresent([NoteAttachment].self, forKey: .attachments),
            folderPosition: try container.decodeIfPresent(BoardPoint.self, forKey: .folderPosition),
            size: try container.decodeIfPresent(BoardSize.self, forKey: .size),
            titleSetByUser: try container.decodeIfPresent(Bool.self, forKey: .titleSetByUser) ?? false)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(parentID, forKey: .parentID)
        try container.encode(position, forKey: .position)
        try container.encodeIfPresent(fileName, forKey: .fileName)
        try container.encodeIfPresent(text, forKey: .text)
        try container.encodeIfPresent(caption, forKey: .caption)
        try container.encodeIfPresent(checklist, forKey: .checklist)
        try container.encodeIfPresent(stickyColor, forKey: .stickyColor)
        try container.encodeIfPresent(imageMetadata, forKey: .imageMetadata)
        try container.encodeIfPresent(tag, forKey: .tag)
        try container.encodeIfPresent(keySentences, forKey: .keySentences)
        try container.encodeIfPresent(link, forKey: .link)
        try container.encodeIfPresent(reminder, forKey: .reminder)
        try container.encodeIfPresent(music, forKey: .music)
        try container.encodeIfPresent(contact, forKey: .contact)
        try container.encodeIfPresent(fileReference, forKey: .fileReference)
        try container.encodeIfPresent(appLink, forKey: .appLink)
        try container.encodeIfPresent(table, forKey: .table)
        try container.encodeIfPresent(plot, forKey: .plot)
        try container.encodeIfPresent(colorTag, forKey: .colorTag)
        // Sem etiqueta, a chave fica de fora: o cartão grava os mesmos bytes de antes da versão 16.
        if !tags.isEmpty {
            try container.encode(tags, forKey: .tags)
        }
        // Idem para os destaques de PDF (versão 19).
        if !highlights.isEmpty {
            try container.encode(highlights, forKey: .highlights)
        }
        try container.encodeIfPresent(attachments, forKey: .attachments)
        try container.encodeIfPresent(folderPosition, forKey: .folderPosition)
        try container.encodeIfPresent(size, forKey: .size)
        // Só gravada quando verdadeira: os demais cartões mantêm os mesmos bytes.
        if titleSetByUser { try container.encode(true, forKey: .titleSetByUser) }
    }
}

extension BoardItem {
    /// Cada propriedade guardada do cartão, menos o `id`, que o identifica. O valor é a chave do JSON: o iCloud guarda e compara
    /// o cartão campo a campo, e uma propriedade nova precisa de um caso aqui (o teste das chaves do JSON avisa quando falta).
    public enum Field: String, CaseIterable, Sendable {
        case kind, title, createdAt, parentID, position, fileName, text, caption
        case checklist, stickyColor, imageMetadata, tag, keySentences, link, reminder, music, contact, fileReference, appLink
        case table, plot, colorTag, tags, highlights, attachments, folderPosition, size
        case titleSetByUser
    }

    /// Os campos que diferem entre este cartão e `other`. O `id` não entra: é o que liga um cartão ao outro.
    public func changedFields(from other: BoardItem) -> Set<Field> {
        Set(Field.allCases.filter { differs(in: $0, from: other) })
    }

    /// O `switch` é exaustivo de propósito: um caso novo de `Field` não compila até ter a comparação.
    private func differs(in field: Field, from other: BoardItem) -> Bool {
        switch field {
        case .kind: kind != other.kind
        case .title: title != other.title
        case .createdAt: createdAt != other.createdAt
        case .parentID: parentID != other.parentID
        case .position: position != other.position
        case .fileName: fileName != other.fileName
        case .text: text != other.text
        case .caption: caption != other.caption
        case .checklist: checklist != other.checklist
        case .stickyColor: stickyColor != other.stickyColor
        case .imageMetadata: imageMetadata != other.imageMetadata
        case .tag: tag != other.tag
        case .keySentences: keySentences != other.keySentences
        case .link: link != other.link
        case .reminder: reminder != other.reminder
        case .music: music != other.music
        case .contact: contact != other.contact
        case .fileReference: fileReference != other.fileReference
        case .appLink: appLink != other.appLink
        case .table: table != other.table
        case .plot: plot != other.plot
        case .colorTag: colorTag != other.colorTag
        case .tags: tags != other.tags
        case .highlights: highlights != other.highlights
        case .attachments: attachments != other.attachments
        case .folderPosition: folderPosition != other.folderPosition
        case .size: size != other.size
        case .titleSetByUser: titleSetByUser != other.titleSetByUser
        }
    }
}

extension BoardItem {
    /// Texto que representa o cartão: o corpo, se houver, senão o título.
    public var displayText: String { text ?? title }

    /// O corpo sem a primeira linha, quando ela é o título automático, para o cartão não a mostrar duas vezes. Só uma primeira linha
    /// inteira pode substituir o título.
    public var bodyAfterMatchingTitle: Substring? {
        guard !title.isEmpty, !titleSetByUser, let text, text.hasPrefix(title) else { return nil }
        let rest = text.dropFirst(title.count)
        guard rest.isEmpty || rest.first?.isNewline == true else { return nil }
        return rest
    }

    /// O título que a faixa do cartão mostra: só o de foto e vídeo que a pessoa deu (o automático vem do nome do arquivo).
    public var shownMediaTitle: String? {
        guard titleSetByUser, kind == .image || kind == .video, !title.isEmpty else { return nil }
        return title
    }

    /// A faixa do cartão (título dado pela pessoa e/ou legenda) está à mostra: o selo de vídeo sai de baixo dela.
    public var hasCaptionStrip: Bool { shownMediaTitle != nil || caption?.isEmpty == false }

    /// Nota sem título nem corpo, ou post-it sem texto: um cartão novo que ficou vazio.
    public var isBlank: Bool {
        let body = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .text: return body.isEmpty && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .sticky: return body.isEmpty
        default: return false
        }
    }

    /// Post-it solto num lugar livre da pasta onde está: fica fora das colunas, por cima dos outros cartões.
    public var isPlacedInFolder: Bool { kind == .sticky && parentID != nil && folderPosition != nil }

    /// Lista do cartão; uma lista sem conteúdo vira um documento vazio com o título.
    public var checklistDocument: ChecklistDocument {
        checklist ?? ChecklistDocument(title: title, sections: [])
    }
}

extension BoardItem {
    /// Arquivos que precisam existir em `Items/`: o do cartão e os dos anexos, sem repetição.
    public var requiredAssetFileNames: [String] {
        assetFileNames(includeTextReferences: false)
    }

    /// Os anexos da nota que são cartões embutidos, na ordem em que estão guardados.
    public var embeddedCards: [NoteAttachment] {
        (attachments ?? []).filter(\.isCard)
    }

    /// Lugar do Mapas sem título escrito pela pessoa: o `title` guardado pode ter vindo do MapKit e não aparece fora do mapa visível
    /// (busca, Abrir Rápido, pastas, voz, cópias). Ver `AppLinkSnapshot.hasAuthoredMapTitle`.
    public var hasUnauthoredMapTitle: Bool {
        guard let appLink, appLink.app == .maps else { return false }
        return !appLink.hasAuthoredMapTitle(title, titleSetByUser: titleSetByUser)
    }

    /// O cartão embutido de id `id`, se a nota o guarda.
    public func embeddedCard(id: UUID) -> EmbeddedCard? {
        (attachments ?? []).first { $0.cardID == id }?.card
    }

    /// Todos os arquivos de `Items/` ligados ao cartão: os obrigatórios e, numa nota, os que o texto cita. Cartões embutidos
    /// ficam de fora: não têm arquivo.
    public var assetFileNames: [String] {
        assetFileNames(includeTextReferences: true)
    }

    private func assetFileNames(includeTextReferences: Bool) -> [String] {
        let attachmentCount = attachments?.count ?? 0
        var names: [String] = []
        names.reserveCapacity((fileName == nil ? 0 : 1) + attachmentCount)
        var seen = Set<String>()
        seen.reserveCapacity(names.capacity)

        if let fileName, seen.insert(fileName).inserted {
            names.append(fileName)
        }
        for attachment in attachments ?? [] where !attachment.isCard && seen.insert(attachment.fileName).inserted {
            names.append(attachment.fileName)
        }
        if includeTextReferences, kind == .text, let text {
            for name in NoteImageMarkup.referencedFileNames(in: text) where seen.insert(name).inserted {
                names.append(name)
            }
        }
        return names
    }
}

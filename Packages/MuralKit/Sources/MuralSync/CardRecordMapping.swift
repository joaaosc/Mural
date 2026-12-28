#if DEBUG
import Foundation
import MuralKit
import OSLog

/// Os erros ao converter entre o conteúdo do mural e os registros do iCloud.
public enum CardRecordMappingError: Error, Equatable, Sendable {
    /// Os campos do cartão passam de `CardRecordMapping.maximumFieldBytes`, e o iCloud recusaria o registro inteiro.
    case recordTooLarge(UUID)
    /// O registro não pode ser lido: é de outro tipo, o nome não é o esperado, falta um campo obrigatório, um campo tem o tipo
    /// errado ou o JSON de um campo está ilegível. A mensagem diz qual.
    case invalidRecord(String)
    /// O arquivo de mídia (pelo nome) tem localização e o sistema não consegue tirá-la (formato que não se regrava, como RAW ou
    /// .avi): ele não sobe ao iCloud. Como `recordTooLarge`, é definitivo: o registro sai da fila e o mural ganha aviso.
    case mediaLocationNotRemoved(String)
}

/// O que `CardRecordMapping.card(from:)` entendeu de um registro de cartão.
public enum CardDecoding: Equatable, Sendable {
    /// O cartão, sempre na forma `SharedFieldPolicy.shared`, e o número de empilhamento, quando o registro trazia um.
    case card(BoardItem, layer: Double?)
    /// Registro de um app mais novo: tipo de cartão, cor ou versão do formato que esta build não conhece. Quem chama o deixa como
    /// está no iCloud, sem apagar nem regravar, senão perderia o que o app novo guardou.
    case unsupported
}

/// O que um registro de texto livre traz para esta build.
public enum FreeTextDecoding: Equatable, Sendable {
    case freeText(BoardFreeText)
    /// Registro de um app mais novo (versão do formato maior que `Board.currentFormatVersion`): fica como está no iCloud, sem apagar
    /// nem regravar, como o cartão `CardDecoding.unsupported`.
    case unsupported
}

/// O que um registro de ligação entre cartões traz para esta build.
public enum ConnectorDecoding: Equatable, Sendable {
    case connector(BoardConnector)
    /// Registro de um app mais novo (versão do formato maior que `Board.currentFormatVersion`): fica como está no iCloud, sem apagar
    /// nem regravar, como o texto livre `FreeTextDecoding.unsupported`.
    case unsupported
}

/// Traduz o conteúdo do mural (cartão, texto livre, ligação, nome do mural e arquivo de mídia) de e para os campos de um registro do
/// iCloud.
///
/// As datas viajam como `.double(timeIntervalSinceReferenceDate)`, nunca como um tipo data: a ida e volta precisa devolver o mesmo
/// valor, bit a bit. Se o iCloud devolvesse uma data diferente da enviada, o Mac veria diferença entre o cartão que tem e o que o
/// iCloud devolveu e o reenviaria para sempre.
public enum CardRecordMapping {
    /// O limite dos campos de um cartão, em bytes: a soma dos tamanhos em UTF-8 dos textos e dos dados. O iCloud recusa um registro
    /// com mais de 1 MB (os arquivos ficam de fora), e a folga cobre o que não entra na soma: nomes dos campos, números e cabeçalho.
    public static let maximumFieldBytes = 900_000

    // MARK: Cartão

    /// Os campos do registro de um cartão, com o número de empilhamento `layer`.
    ///
    /// O cartão deve chegar na forma `SharedFieldPolicy.shared`: sem as frases curtas, e com o link e a música sem os arquivos e
    /// sem o estado da prévia, que são de cada Mac. Por segurança a forma `shared` é aplicada de novo aqui, então nada local sai.
    /// Lista, metadados da imagem, link, lembrete, música, anexos, etiquetas e destaques viajam como JSON; campo sem valor (ou lista
    /// vazia de etiquetas ou destaques) não vira campo do registro.
    /// - Throws: `CardRecordMappingError.recordTooLarge` se os campos somam mais de `maximumFieldBytes`.
    public static func fields(for item: BoardItem, layer: Double) throws -> [String: CloudValue] {
        let shared = SharedFieldPolicy.shared(item)
        var values: [CloudSchema.Key: CloudValue] = [
            .kind: .string(shared.kind.rawValue),
            .title: .string(shared.title),
            .createdAt: .double(shared.createdAt.timeIntervalSinceReferenceDate),
            .x: .double(shared.position.x),
            .y: .double(shared.position.y),
            .layer: .double(layer),
            .formatVersion: .int(Int64(Board(items: [shared]).requiredFormatVersion)),
        ]
        values[.parentID] = shared.parentID.map { .string($0.uuidString) }
        values[.folderX] = shared.folderPosition.map { .double($0.x) }
        values[.folderY] = shared.folderPosition.map { .double($0.y) }
        values[.width] = shared.size.map { .double($0.width) }
        values[.height] = shared.size.map { .double($0.height) }
        values[.fileName] = shared.fileName.map { .string($0) }
        values[.text] = shared.text.map { .string($0) }
        values[.caption] = shared.caption.map { .string($0) }
        values[.stickyColor] = shared.stickyColor.map { .string($0.rawValue) }
        values[.colorTag] = shared.colorTag.map { .string($0.rawValue) }
        values[.tag] = shared.tag.map { .string($0) }
        values[.checklist] = try shared.checklist.map { .data(try SyncJSON.encode($0)) }
        values[.imageMetadata] = try shared.imageMetadata.map { .data(try SyncJSON.encode($0)) }
        values[.link] = try shared.link.map { .data(try SyncJSON.encode($0)) }
        values[.reminder] = try shared.reminder.map { .data(try SyncJSON.encode($0)) }
        values[.music] = try shared.music.map { .data(try SyncJSON.encode($0)) }
        values[.contact] = try shared.contact.map { .data(try SyncJSON.encode($0)) }
        values[.fileReference] = try shared.fileReference.map { .data(try SyncJSON.encode($0)) }
        values[.appLink] = try shared.appLink.map { .data(try SyncJSON.encode($0)) }
        values[.table] = try shared.table.map { .data(try SyncJSON.encode($0)) }
        values[.plot] = try shared.plot.map { .data(try SyncJSON.encode($0)) }
        values[.attachments] = try shared.attachments.map { .data(try SyncJSON.encode($0)) }
        // Sem etiqueta não há campo, como no arquivo: o registro de um cartão sem etiquetas fica igual ao de antes.
        values[.tags] = shared.tags.isEmpty ? nil : .data(try SyncJSON.encode(shared.tags))
        // Idem para os destaques de PDF (formato 19).
        values[.highlights] = shared.highlights.isEmpty ? nil : .data(try SyncJSON.encode(shared.highlights))
        // Só a marca verdadeira vira campo, como no arquivo: o registro de um cartão de título automático fica igual ao de antes.
        values[.titleSetByUser] = shared.titleSetByUser ? .int(1) : nil

        guard values.values.reduce(0, { $0 + payloadBytes(of: $1) }) <= maximumFieldBytes else {
            throw CardRecordMappingError.recordTooLarge(item.id)
        }
        return rawFields(values)
    }

    /// O cartão de um registro, na forma `SharedFieldPolicy.shared`. O `id` é o nome do registro.
    ///
    /// Registro de um app mais novo (versão do formato maior que `Board.currentFormatVersion`, ou um tipo de cartão ou uma cor que
    /// esta build não conhece) dá `.unsupported`, sem ler o resto: o que ele guarda além disso pode ter mudado de forma.
    /// - Throws: `CardRecordMappingError.invalidRecord` se o registro não é de cartão, o nome não é o `uuidString` do cartão, falta
    ///   `kind`, `title`, `createdAt`, `x` ou `y`, um campo tem o tipo errado, o JSON de um campo está ilegível, `folderX` e
    ///   `folderY` (ou `width` e `height`) não vêm juntos ou um nome de arquivo sai de `Items/`.
    public static func card(from record: CloudRecord) throws -> CardDecoding {
        let id = try entityID(of: record, type: .card)
        let reader = FieldReader(record: record)

        if let version = try reader.int(.formatVersion), version > Int64(Board.currentFormatVersion) { return .unsupported }
        let rawKind = try reader.require(reader.string(.kind), .kind)
        guard let kind = ItemKind(rawValue: rawKind) else { return .unsupported }

        let title = try reader.require(reader.string(.title), .title)
        let createdAt = try reader.require(reader.double(.createdAt), .createdAt)
        // Coordenada estranha (NaN, infinito, enorme) de outro Mac ou de um registro corrompido é presa ao mural, como na importação.
        let position = BoardLayout.withinLimits(
            BoardPoint(x: try reader.require(reader.double(.x), .x), y: try reader.require(reader.double(.y), .y)))

        var stickyColor: StickyColor?
        if let raw = try reader.string(.stickyColor) {
            guard let color = StickyColor(rawValue: raw) else { return .unsupported }
            stickyColor = color
        }
        var colorTag: TagColor?
        if let raw = try reader.string(.colorTag) {
            guard let color = TagColor(rawValue: raw) else { return .unsupported }
            colorTag = color
        }

        let folderPosition: BoardPoint?
        switch (try reader.double(.folderX), try reader.double(.folderY)) {
        case (let x?, let y?): folderPosition = BoardLayout.withinLimits(BoardPoint(x: x, y: y))
        case (nil, nil): folderPosition = nil
        default: throw CardRecordMappingError.invalidRecord("folderX e folderY precisam vir juntos")
        }
        let size = try size(from: reader)
        let link = try reader.json(LinkInfo.self, .link)
        guard link?.hasSafeAddressesAndFiles != false else {
            throw CardRecordMappingError.invalidRecord("dados de link inválidos")
        }
        // O decodificador de AppLinkSnapshot verifica app e endereço e descarta coordenadas inválidas.
        let appLink = try reader.json(AppLinkSnapshot.self, .appLink)

        let table = try reader.json(TableSnapshot.self, .table)
        guard table?.isValid != false else { throw CardRecordMappingError.invalidRecord("tabela fora dos limites") }
        let plot = try reader.json(PlotSnapshot.self, .plot)
        guard plot?.isValid != false else { throw CardRecordMappingError.invalidRecord("função fora dos limites") }

        let fileName = try reader.string(.fileName)
        let attachments = try reader.json([NoteAttachment].self, .attachments)
        // O nome vem de outra pessoa e vira caminho em `Items/`: nada de sair da pasta.
        for name in (fileName.map { [$0] } ?? []) + (attachments ?? []).map(\.fileName) where !BoardRepository.isSafeAssetName(name) {
            throw CardRecordMappingError.invalidRecord("nome de arquivo fora de Items/: \(name)")
        }
        // Cartão embutido e nome `<UUID>.card` andam juntos; o link embutido, como o avulso, é só http ou https.
        for attachment in attachments ?? [] {
            guard attachment.isCard == NoteImageMarkup.isCardAttachmentName(attachment.fileName) else {
                throw CardRecordMappingError.invalidRecord(
                    "anexo com nome e conteúdo de cartão embutido incoerentes: \(attachment.fileName)")
            }
            if case .link(let link)? = attachment.card {
                guard link.hasSafeAddressesAndFiles else {
                    throw CardRecordMappingError.invalidRecord("link embutido com endereço inválido: \(attachment.fileName)")
                }
            }
        }

        let item = BoardItem(
            id: id,
            kind: kind,
            title: title,
            createdAt: date(createdAt),
            parentID: try reader.uuid(.parentID),
            position: position,
            fileName: fileName,
            text: try reader.string(.text),
            caption: try reader.string(.caption),
            checklist: try reader.json(ChecklistDocument.self, .checklist),
            stickyColor: stickyColor,
            imageMetadata: try reader.json(ImageMetadata.self, .imageMetadata),
            tag: try reader.string(.tag),
            keySentences: nil,
            link: link,
            reminder: try reader.json(ReminderSnapshot.self, .reminder),
            music: try reader.json(MusicSnapshot.self, .music),
            contact: try reader.json(ContactSnapshot.self, .contact),
            fileReference: try reader.json(FileReferenceInfo.self, .fileReference),
            appLink: appLink,
            table: table,
            plot: plot,
            colorTag: colorTag,
            tags: try reader.json([String].self, .tags) ?? [],
            // Vem de outra pessoa: um destaque ilegível some e a lista passa pelos tetos, como ao importar um pacote.
            highlights: PDFHighlight.normalize(try reader.json(PDFHighlightList.self, .highlights)?.highlights ?? []),
            attachments: attachments,
            folderPosition: folderPosition,
            size: size,
            titleSetByUser: (try reader.int(.titleSetByUser) ?? 0) != 0)
        // Camada NaN ou infinita, que só um registro corrompido traz, vira `nil` (a ordem padrão): o `JSONEncoder` recusa esses números.
        return .card(SharedFieldPolicy.shared(item), layer: try reader.double(.layer).flatMap { $0.isFinite ? $0 : nil })
    }

    // MARK: Texto livre

    /// Os campos do registro de um texto livre, com a versão do formato que ele exige: como no cartão, um campo novo do texto livre
    /// sobe essa versão, e um app mais velho deixa o registro como está em vez de regravá-lo sem o campo.
    public static func fields(for freeText: BoardFreeText) -> [String: CloudValue] {
        var values: [CloudSchema.Key: CloudValue] = [
            .text: .string(freeText.text),
            .x: .double(freeText.position.x),
            .y: .double(freeText.position.y),
            .createdAt: .double(freeText.createdAt.timeIntervalSinceReferenceDate),
            .formatVersion: .int(Int64(Board(freeTexts: [freeText]).requiredFormatVersion)),
        ]
        values[.width] = freeText.size.map { .double($0.width) }
        values[.height] = freeText.size.map { .double($0.height) }
        values[.alignment] = freeText.alignment.map { .string($0.rawValue) }
        return rawFields(values)
    }

    /// O texto livre de um registro. O `id` é o nome do registro. Registro de versão do formato maior que
    /// `Board.currentFormatVersion` dá `.unsupported`, sem ler o resto; registro sem a versão é lido normalmente.
    /// - Throws: `CardRecordMappingError.invalidRecord` se o registro não é de texto livre, o nome não é o `uuidString` dele,
    ///   falta `text`, `x`, `y` ou `createdAt`, um campo tem o tipo errado ou `width` e `height` não vêm juntos.
    public static func freeText(from record: CloudRecord) throws -> FreeTextDecoding {
        let id = try entityID(of: record, type: .freeText)
        let reader = FieldReader(record: record)
        if let version = try reader.int(.formatVersion), version > Int64(Board.currentFormatVersion) { return .unsupported }
        return .freeText(
            BoardFreeText(
                id: id,
                text: try reader.require(reader.string(.text), .text),
                position: BoardLayout.withinLimits(
                    BoardPoint(x: try reader.require(reader.double(.x), .x), y: try reader.require(reader.double(.y), .y))),
                createdAt: date(try reader.require(reader.double(.createdAt), .createdAt)),
                size: try size(from: reader),
                alignment: try reader.string(.alignment).flatMap(BoardFreeText.Alignment.init(rawValue:))))
    }

    /// Data de um registro: NaN ou infinito, que só um registro corrompido traz, vira o marco zero, porque o `JSONEncoder` recusa
    /// esses números e o mural deixaria de gravar.
    private static func date(_ seconds: Double) -> Date {
        if !seconds.isFinite { Logger.sync.notice("Data não finita num registro do iCloud trocada pelo marco zero") }
        return Date(timeIntervalSinceReferenceDate: seconds.isFinite ? seconds : 0)
    }

    /// O tamanho guardado no registro: largura e altura vêm juntas, ou nenhuma (o tamanho padrão).
    private static func size(from reader: FieldReader) throws -> BoardSize? {
        switch (try reader.double(.width), try reader.double(.height)) {
        // NaN ou infinito, que só um registro corrompido traz, vira o tamanho padrão: o `JSONEncoder` recusa esses números.
        case (let width?, let height?): return width.isFinite && height.isFinite ? BoardSize(width: width, height: height) : nil
        case (nil, nil): return nil
        default: throw CardRecordMappingError.invalidRecord("width e height precisam vir juntos")
        }
    }

    public static func fields(for diagram: BoardDiagram) throws -> [String: CloudValue] {
        guard diagram.isValid else { throw CardRecordMappingError.invalidRecord("diagrama inválido") }
        let data = try SyncJSON.encode(diagram)
        guard data.count <= maximumFieldBytes else { throw CardRecordMappingError.recordTooLarge(diagram.id) }
        return rawFields([.diagram: .data(data), .formatVersion: .int(Int64(Board.diagramsFormatVersion))])
    }

    public static func diagram(from record: CloudRecord) throws -> BoardDiagram? {
        let id = try entityID(of: record, type: .diagram)
        let reader = FieldReader(record: record)
        if let version = try reader.int(.formatVersion), version > Int64(Board.currentFormatVersion) { return nil }
        let value = try reader.require(reader.json(BoardDiagram.self, .diagram), .diagram)
        guard value.id == id, value.isValid else { throw CardRecordMappingError.invalidRecord("id do diagrama divergente") }
        return value
    }

    // MARK: Ligação

    /// Os campos do registro de uma ligação entre cartões: os ids dos dois cartões, a ponta da seta, a cor (só quando não é a padrão),
    /// a data de criação e a versão do formato que ela exige. Como no texto livre, a ligação é gravada e apagada inteira.
    public static func fields(for connector: BoardConnector) -> [String: CloudValue] {
        var values: [CloudSchema.Key: CloudValue] = [
            .fromID: .string(connector.from.uuidString),
            .toID: .string(connector.to.uuidString),
            .head: .string(connector.head.rawValue),
            .createdAt: .double(connector.createdAt.timeIntervalSinceReferenceDate),
            .formatVersion: .int(Int64(Board(connectors: [connector]).requiredFormatVersion)),
        ]
        // Sem cor não há campo, como no arquivo: a ligação de cor padrão não ganha uma cor fixa só por ter ido ao iCloud.
        values[.color] = connector.color.map { .string($0.hex) }
        return rawFields(values)
    }

    /// A ligação de um registro. O `id` é o nome do registro. Registro de versão do formato maior que `Board.currentFormatVersion` dá
    /// `.unsupported`, sem ler o resto; registro sem a versão é lido normalmente.
    ///
    /// A leitura é estrita, como a do arquivo: uma ponta de seta que esta build não conhece fica recusada, e não `.unsupported`,
    /// porque uma ponta nova de um app mais novo vem com a versão do formato dele (a verificação acima a pega antes). Se as pontas
    /// existem como cartões do mural, quem confere é o conserto da estrutura (`Board.repairStructure`), depois da junção.
    /// - Throws: `CardRecordMappingError.invalidRecord` se o registro não é de ligação, o nome não é o `uuidString` dela, falta
    ///   `fromID`, `toID`, `head` ou `createdAt`, um campo tem o tipo errado, um id de cartão não é UUID ou aponta para o mesmo
    ///   cartão dos dois lados, `head` não é uma ponta de seta conhecida ou `color` não é uma cor `#RRGGBB` ou `#RRGGBBAA`.
    public static func connector(from record: CloudRecord) throws -> ConnectorDecoding {
        let id = try entityID(of: record, type: .connector)
        let reader = FieldReader(record: record)
        if let version = try reader.int(.formatVersion), version > Int64(Board.currentFormatVersion) { return .unsupported }

        let from = try reader.require(reader.uuid(.fromID), .fromID)
        let to = try reader.require(reader.uuid(.toID), .toID)
        guard from != to else {
            throw CardRecordMappingError.invalidRecord("fromID e toID apontam para o mesmo cartão")
        }
        let rawHead = try reader.require(reader.string(.head), .head)
        guard let head = BoardConnector.Head(rawValue: rawHead) else {
            throw CardRecordMappingError.invalidRecord("o campo head não é uma ponta de seta conhecida: \(rawHead)")
        }
        var color: InkColor?
        if let rawColor = try reader.string(.color) {
            guard let parsed = InkColor(hex: rawColor) else {
                throw CardRecordMappingError.invalidRecord("o campo color não é uma cor: \(rawColor)")
            }
            color = parsed
        }
        return .connector(
            BoardConnector(
                id: id, from: from, to: to, head: head, color: color,
                createdAt: date(try reader.require(reader.double(.createdAt), .createdAt))))
    }

    // MARK: Mural

    /// Os campos do registro do mural: o nome e a versão do formato que o conteúdo sincronizado exige (`Board.syncFormatVersion`).
    /// A tinta não vai ao iCloud e por isso não conta: com ela, um Mac com uma build anterior recusaria o mural inteiro. As ligações
    /// vão ao iCloud e contam: uma build anterior ao formato 17 as perderia ao regravar o mural, então vê o mural como "de um app
    /// mais novo" e o deixa como está.
    public static func boardFields(name: String, board: Board) -> [String: CloudValue] {
        rawFields([
            .name: .string(name),
            .formatVersion: .int(Int64(board.syncFormatVersion)),
        ])
    }

    /// O nome do mural, ou `nil` se o registro não é do mural ou não tem nome.
    public static func boardName(from record: CloudRecord) -> String? {
        guard record.type == CloudSchema.RecordType.mural.rawValue,
            case .string(let name)? = record.fields[CloudSchema.Key.name.rawValue]
        else { return nil }
        return name
    }

    /// A versão do formato que o registro do mural declara, ou `nil` se o registro não é do mural ou não a traz. Quem sincroniza
    /// recusa editar um mural gravado por um app mais novo (versão maior que `Board.currentFormatVersion`): regravá-lo perderia o que
    /// o app novo guardou.
    public static func boardFormatVersion(from record: CloudRecord) -> Int? {
        guard record.type == CloudSchema.RecordType.mural.rawValue,
            case .int(let version)? = record.fields[CloudSchema.Key.formatVersion.rawValue]
        else { return nil }
        return Int(exactly: version)
    }

    // MARK: Arquivo de mídia

    /// Os campos do registro de um arquivo de `Items/`: o arquivo e o cartão a que ele pertence. O nome do registro é o do arquivo.
    public static func mediaFields(fileURL: URL, cardID: UUID) -> [String: CloudValue] {
        rawFields([
            .file: .asset(fileURL),
            .cardID: .string(cardID.uuidString),
        ])
    }

    /// O nome do arquivo (o do registro) e onde o iCloud o deixou, ou `nil` se o registro não é de arquivo de mídia, não traz o
    /// arquivo ou tem um nome que sairia de `Items/`: o nome vem de outra pessoa e vira caminho no disco.
    public static func mediaFile(from record: CloudRecord) -> (fileName: String, url: URL)? {
        guard record.type == CloudSchema.RecordType.mediaFile.rawValue,
            BoardRepository.isSafeAssetName(record.id.name),
            case .asset(let url)? = record.fields[CloudSchema.Key.file.rawValue]
        else { return nil }
        return (record.id.name, url)
    }

    /// O cartão a que o registro de um arquivo de mídia diz pertencer, ou `nil` se o registro não é de arquivo, não traz o cartão
    /// ou o campo não é um UUID.
    public static func mediaCardID(from record: CloudRecord) -> UUID? {
        guard record.type == CloudSchema.RecordType.mediaFile.rawValue,
            case .string(let text)? = record.fields[CloudSchema.Key.cardID.rawValue]
        else { return nil }
        return UUID(uuidString: text)
    }

    // MARK: Interno

    /// Os campos com o nome que vai para o iCloud.
    private static func rawFields(_ values: [CloudSchema.Key: CloudValue]) -> [String: CloudValue] {
        Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) })
    }

    /// O que o campo pesa no limite do registro: o texto em UTF-8 e os bytes do dado. Números e arquivos não contam.
    private static func payloadBytes(of value: CloudValue) -> Int {
        switch value {
        case .string(let text): text.utf8.count
        case .data(let data): data.count
        case .int, .double, .asset: 0
        }
    }

    /// O id de um cartão, texto livre ou ligação, que é o nome do registro. Recusa registro de outro tipo e nome que não seja o
    /// `uuidString` do id: o nome de um registro distingue maiúsculas de minúsculas, então outro formato daria um segundo registro para
    /// o mesmo id.
    private static func entityID(of record: CloudRecord, type: CloudSchema.RecordType) throws -> UUID {
        guard record.type == type.rawValue else {
            throw CardRecordMappingError.invalidRecord("o registro é do tipo \(record.type), não \(type.rawValue)")
        }
        guard let id = UUID(uuidString: record.id.name), id.uuidString == record.id.name else {
            throw CardRecordMappingError.invalidRecord("o nome do registro não é um UUID: \(record.id.name)")
        }
        return id
    }
}

/// Lê os campos de um registro com o tipo certo. Campo ausente dá `nil`; campo com outro tipo é erro, para um registro
/// malformado nunca virar um cartão com o campo calado.
private struct FieldReader {
    let record: CloudRecord

    func string(_ key: CloudSchema.Key) throws -> String? {
        guard let value = record.fields[key.rawValue] else { return nil }
        guard case .string(let text) = value else { throw wrongType(key) }
        return text
    }

    func int(_ key: CloudSchema.Key) throws -> Int64? {
        guard let value = record.fields[key.rawValue] else { return nil }
        guard case .int(let number) = value else { throw wrongType(key) }
        return number
    }

    func double(_ key: CloudSchema.Key) throws -> Double? {
        guard let value = record.fields[key.rawValue] else { return nil }
        guard case .double(let number) = value else { throw wrongType(key) }
        return number
    }

    func data(_ key: CloudSchema.Key) throws -> Data? {
        guard let value = record.fields[key.rawValue] else { return nil }
        guard case .data(let bytes) = value else { throw wrongType(key) }
        return bytes
    }

    /// Um UUID guardado como texto.
    func uuid(_ key: CloudSchema.Key) throws -> UUID? {
        guard let text = try string(key) else { return nil }
        guard let uuid = UUID(uuidString: text) else {
            throw CardRecordMappingError.invalidRecord("o campo \(key.rawValue) não é um UUID")
        }
        return uuid
    }

    /// Um valor guardado como JSON (ver `SyncJSON`).
    func json<Value: Decodable>(_ type: Value.Type, _ key: CloudSchema.Key) throws -> Value? {
        guard let bytes = try data(key) else { return nil }
        do {
            return try SyncJSON.decode(type, from: bytes)
        } catch {
            throw CardRecordMappingError.invalidRecord("o campo \(key.rawValue) tem JSON ilegível")
        }
    }

    /// O valor de um campo obrigatório.
    func require<Value>(_ value: Value?, _ key: CloudSchema.Key) throws -> Value {
        guard let value else { throw CardRecordMappingError.invalidRecord("falta o campo \(key.rawValue)") }
        return value
    }

    private func wrongType(_ key: CloudSchema.Key) -> CardRecordMappingError {
        .invalidRecord("o campo \(key.rawValue) tem o tipo errado")
    }
}
#endif

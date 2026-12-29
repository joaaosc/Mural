import CoreGraphics
import Foundation
import ImageIO

/// Ajusta um mural vindo de fora para que nada do que o pacote declara quebre a exibição ou toque em dados da pessoa.
/// Roda só na importação, depois da conferência do pacote e antes de gravar; o mural interno nunca passa por aqui.
enum BoardImportNormalizer {
    static let maximumFreeTexts = 10_000
    static let maximumTextBytes = 4 * 1024 * 1024
    static let maximumTitleCharacters = 1_000
    static let maximumTagCharacters = 100
    static let maximumLinkAttempts = 64

    /// `itemsURL` é a pasta `Items/` da cópia em staging, de onde saem as dimensões e o tamanho reais das imagens.
    static func normalize(_ board: Board, itemsURL: URL) throws -> Board {
        guard board.freeTexts.count <= maximumFreeTexts else {
            throw BoardPortablePackageError.tooManyFreeTexts(limit: maximumFreeTexts)
        }
        guard board.diagrams.count <= 1_000 else {
            throw BoardPortablePackageError.invalidBoard("Quantidade de diagramas excede o limite")
        }
        var board = board
        for index in board.items.indices {
            try normalize(&board.items[index], itemsURL: itemsURL)
        }
        let ink = normalizedInk(board.ink)
        if ink != board.ink {
            board.ink = ink
            // Só a tinta mudou de forma: a versão volta a ser a do conteúdo (sem traço nenhum, a de antes da tinta).
            board.formatVersion = board.requiredFormatVersion
        }
        // Depois dos cartões, que não mudam de id aqui: as pontas das ligações são conferidas contra os cartões que ficam.
        let connectors = normalizedConnectors(board.connectors, items: board.items)
        if connectors != board.connectors {
            board.connectors = connectors
            // Como na tinta: sem ligação nenhuma, a versão volta a ser a de antes das ligações.
            board.formatVersion = board.requiredFormatVersion
        }
        var seen = Set<UUID>()
        for index in board.freeTexts.indices {
            guard board.freeTexts[index].text.utf8.count <= maximumTextBytes else {
                throw BoardPortablePackageError.textTooLarge(board.freeTexts[index].id)
            }
            // O primeiro texto com o id o mantém; os repetidos ganham um novo, para não se confundirem na seleção e na edição.
            if !seen.insert(board.freeTexts[index].id).inserted {
                var fresh = UUID()
                while !seen.insert(fresh).inserted { fresh = UUID() }
                board.freeTexts[index].id = fresh
            }
            board.freeTexts[index].position = BoardLayout.withinLimits(board.freeTexts[index].position)
        }
        var diagramIDs = Set(board.items.map(\.id) + board.freeTexts.map(\.id) + board.connectors.map(\.id))
        for index in board.diagrams.indices {
            if !diagramIDs.insert(board.diagrams[index].id).inserted {
                var fresh = UUID()
                while !diagramIDs.insert(fresh).inserted { fresh = UUID() }
                board.diagrams[index].id = fresh
            }
            board.diagrams[index].position = BoardLayout.withinLimits(board.diagrams[index].position)
        }
        // Um pacote que declara menos do que o conteúdo pede seria aceito por uma versão antiga do app, que perderia ao gravar o que
        // não conhece. A declaração maior fica: ela só faz a versão antiga recusar o mural.
        board.formatVersion = max(board.formatVersion, board.requiredFormatVersion)
        return board
    }

    /// Traços de fora: cada um normalizado como o mural guarda (`InkStroke.normalized()`: pontos inválidos ou fora de
    /// ±`BoardLayout.maximumCoordinate` saem, no máximo `InkStroke.maximumPoints` pontos, largura dentro dos limites). Os que
    /// ficam sem pontos saem e um id repetido ganha um novo. Ficam os primeiros traços, até `Board.maximumInkStrokes` traços e
    /// `Board.maximumInkPoints` pontos: os do fim que passam saem.
    ///
    /// O conteúdo de um traço não recusa o pacote: a tinta é desenho, e o pior que um traço consertado faz é aparecer
    /// diferente. O pacote só é recusado antes, se o `board.json` não decodifica (cor inválida, coordenadas sem par, ferramenta
    /// desconhecida) ou passa do tamanho máximo.
    static func normalizedInk(_ strokes: [InkStroke]) -> [InkStroke] {
        var seen = Set<UUID>()
        var result: [InkStroke] = []
        result.reserveCapacity(min(strokes.count, Board.maximumInkStrokes))
        var pointCount = 0
        for stroke in strokes {
            guard result.count < Board.maximumInkStrokes else { break }
            var normalized = stroke.normalized()
            guard !normalized.points.isEmpty else { continue }
            guard pointCount + normalized.points.count <= Board.maximumInkPoints else { break }
            pointCount += normalized.points.count
            // O primeiro traço com o id o mantém; o apagador tira traços pelo id, e dois iguais sairiam juntos.
            if !seen.insert(normalized.id).inserted {
                var fresh = UUID()
                while !seen.insert(fresh).inserted { fresh = UUID() }
                normalized.id = fresh
            }
            result.append(normalized)
        }
        return result
    }

    /// Ligações de fora: um id repetido ganha um novo (o primeiro o mantém), porque apagar ligações vai pelo id e duas iguais
    /// sairiam juntas. Depois valem as regras do mural (`Board.validConnectors`: pontas que são cartões do pacote, nada de ligar um
    /// cartão a ele mesmo, uma ligação por par) e ficam as primeiras, até `Board.maximumConnectors`; as do fim que passam saem.
    ///
    /// Como na tinta, uma ligação fora das regras não recusa o pacote: o pior que ela faz é não aparecer. O pacote só é recusado
    /// antes, se o `board.json` não decodifica (um campo obrigatório que falta, uma ponta de seta desconhecida).
    static func normalizedConnectors(_ connectors: [BoardConnector], items: [BoardItem]) -> [BoardConnector] {
        guard !connectors.isEmpty else { return [] }
        var seen = Set<UUID>()
        var renamed = connectors
        for index in renamed.indices {
            if !seen.insert(renamed[index].id).inserted {
                var fresh = UUID()
                while !seen.insert(fresh).inserted { fresh = UUID() }
                renamed[index].id = fresh
            }
        }
        let valid = Board.validConnectors(renamed, itemIDs: Set(items.map(\.id)))
        return Array(valid.prefix(Board.maximumConnectors))
    }

    private static func normalize(_ item: inout BoardItem, itemsURL: URL) throws {
        try ensureTextsFit(item)
        item.position = BoardLayout.withinLimits(item.position)
        item.folderPosition = item.folderPosition.map(BoardLayout.withinLimits)
        if item.title.count > maximumTitleCharacters { item.title = String(item.title.prefix(maximumTitleCharacters)) }
        if let tag = item.tag, tag.count > maximumTagCharacters { item.tag = String(tag.prefix(maximumTagCharacters)) }
        // As etiquetas com nome chegam como o editor as deixaria: um pacote de fora não enche o cartão de etiquetas enormes.
        item.tags = TagName.normalize(item.tags)
        // Destaque só existe em PDF; os de um pacote de fora chegam como o app os deixaria (tetos, ordem, sem intervalo inválido).
        item.highlights = item.kind == .pdf ? PDFHighlight.normalize(item.highlights) : []

        if item.kind == .image, item.imageMetadata != nil, let fileName = item.fileName {
            item.imageMetadata = item.imageMetadata.flatMap { rereadMetadata($0, at: itemsURL.appendingPathComponent(fileName)) }
        }
        if let attachments = item.attachments {
            item.attachments = attachments.map { attachment in
                // Cartão embutido não tem arquivo: nada de pixels. Chega desligado do Lembretes e sem partes locais.
                if var card = attachment.card {
                    if case .reminder(var reminder) = card {
                        reminder.identifier = ""
                        reminder.externalIdentifier = nil
                        card = .reminder(reminder)
                    }
                    return NoteAttachment(
                        fileName: attachment.fileName, pixelWidth: 0, pixelHeight: 0, card: SharedFieldPolicy.sharedCard(card))
                }
                let size = pixelSize(of: itemsURL.appendingPathComponent(attachment.fileName))
                return NoteAttachment(
                    fileName: attachment.fileName,
                    pixelWidth: max(1, size?.width ?? 0),
                    pixelHeight: max(1, size?.height ?? 0))
            }
        }
        // A foto reduzida de um contato é de cada Mac: o pacote não a leva, e o nome que ele declara não aponta para nada.
        if var contact = item.contact {
            contact.thumbnailFile = nil
            item.contact = contact
        }
        // Cartões de música importados chegam apenas com a referência ao item: sem `libraryID` local nem campos legados de catálogo.
        if let music = item.music {
            item.music = SharedFieldPolicy.sharedMusic(music)
        }
        // O marcador de acesso e o caminho são do Mac de quem exportou: aqui não abrem nada, e o caminho não diz nada.
        item.fileReference = item.fileReference.map(SharedFieldPolicy.sharedReference)
        if let source = item.table?.source { item.table?.source?.file = SharedFieldPolicy.sharedReference(source.file) }
        // O evento do cartão de app chega desligado do Calendário, como o lembrete logo abaixo.
        item.appLink?.event?.identifier = ""
        item.appLink?.event?.externalIdentifier = nil
        item.appLink?.event?.isMissing = false
        // Cartões do Mapas importados chegam sem coordenadas nem endereços MapKit persistidos (Anexo 6 §2.5).
        if item.appLink?.app == .maps {
            item.appLink?.place = nil
            item.appLink?.subtitle = nil
        }
        item.appLink?.removeLegacyWeatherPlace()
        // O lembrete chega desligado do app Lembretes: sem identificador, nenhum arquivo consegue ler nem marcar um lembrete real.
        if var reminder = item.reminder {
            reminder.identifier = ""
            reminder.externalIdentifier = nil
            item.reminder = reminder
        }
        if var link = item.link, case .failed(let date, let attempts) = link.preview {
            link.preview = .failed(at: date, attempts: min(max(attempts, 0), maximumLinkAttempts))
            item.link = link
        }
    }

    /// Recusa o cartão se algum campo de texto passa de 4 MB; títulos e etiquetas longos só são cortados depois.
    private static func ensureTextsFit(_ item: BoardItem) throws {
        var texts: [String?] = [item.title, item.text, item.caption, item.tag]
        texts.append(contentsOf: item.tags as [String?])
        if let checklist = item.checklist {
            texts.append(checklist.title)
            texts.append(checklist.intro)
            for section in checklist.sections {
                texts.append(section.title)
                texts.append(contentsOf: section.entries.map(\.text))
            }
        }
        if let contact = item.contact { texts.append(contentsOf: contactTexts(contact)) }
        if let link = item.link {
            texts.append(contentsOf: [link.pageTitle, link.siteName, link.summary])
        }
        for attachment in item.embeddedCards {
            switch attachment.card {
            case .link(let link)?:
                texts.append(contentsOf: [link.pageTitle, link.siteName, link.summary, link.remoteImageURL?.absoluteString])
            case .reminder(let reminder)?:
                texts.append(contentsOf: [reminder.title, reminder.notes, reminder.listTitle, reminder.url?.absoluteString])
            case .contact(let contact)?:
                texts.append(contentsOf: contactTexts(contact))
            case .music(let music)?:
                texts.append(contentsOf: [music.title, music.subtitle, music.albumTitle, music.libraryPlaylistName])
            case nil:
                break
            }
        }
        for case let text? in texts where text.utf8.count > maximumTextBytes {
            throw BoardPortablePackageError.textTooLarge(item.id)
        }
    }

    private static func contactTexts(_ contact: ContactSnapshot) -> [String?] {
        [contact.givenName, contact.familyName, contact.organization]
            + (contact.phones + contact.emails).flatMap { [$0.label, $0.value] }
    }

    /// Dimensões e tamanho vêm do arquivo, não do pacote; sem cabeçalho legível, o cartão fica sem metadados.
    private static func rereadMetadata(_ declared: ImageMetadata, at url: URL) -> ImageMetadata? {
        guard let size = pixelSize(of: url), size.width > 0, size.height > 0 else { return nil }
        var metadata = declared
        metadata.pixelWidth = size.width
        metadata.pixelHeight = size.height
        metadata.fileSizeBytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        metadata.palette = Array(declared.palette.prefix(ImageInspector.defaultPaletteSize))
        return metadata
    }

    /// Lê só o cabeçalho, sem decodificar a imagem, aplicando a orientação EXIF como no `ImageInspector`.
    private static func pixelSize(of url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        return ImageInspector.orientedPixelSize(from: properties)
    }
}

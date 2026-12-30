import AppKit
import StretchText

/// O desenho de um mural para o Finder: a miniatura do arquivo e a prévia da barra de espaço.
///
/// O enquadramento é o da capa (`BoardCoverLayout`) e as medidas são as dos cartões do app, mas o desenho é próprio: as extensões do
/// Finder não carregam a interface do app. Cada tipo de cartão tem uma face simples, sempre clara e só com o que está no arquivo.
// shortcut: sem o tema do mural, as ligações, os gráficos (aparece a tabela) e as fórmulas desenhadas, trazer se a prévia precisar ser
// igual ao app.
public struct BoardSnapshot: Sendable {
    /// O tamanho da página, em pontos: segue a proporção do conteúdo e encosta no máximo pedido em um dos lados.
    public let size: CGSize
    private let layout: BoardCoverLayout
    private let images: [UUID: CGImage]

    /// Lê o mural e as imagens dele, sem gravar nada. Lança quando o app também recusaria abrir o arquivo.
    /// - Parameter scale: pixels por ponto de quem mostra o desenho; decide em que tamanho as fotos são lidas.
    public init(package: URL, fitting maximum: CGSize, scale: CGFloat) async throws {
        let (board, previewNames) = try await BoardPortablePackageService().readForDrawing(package)
        let margin = min(maximum.width, maximum.height) * 0.04
        func layout(in size: CGSize) -> BoardCoverLayout {
            .make(for: board, coverWidth: size.width, coverHeight: size.height, padding: margin, maximumScale: 1.5)
        }
        // O que sobra em volta do conteúdo, no quadro inteiro, diz a proporção dele. Um mural muito comprido não vira uma tira.
        let spare = layout(in: maximum).coverOrigin
        let ratio = min(max((maximum.width - 2 * (spare.x - margin)) / (maximum.height - 2 * (spare.y - margin)), 0.5), 2)
        let width = min(maximum.width, maximum.height * ratio)
        size = CGSize(width: width.rounded(), height: (width / ratio).rounded())
        self.layout = layout(in: size)
        images = await Self.images(for: self.layout, in: package, previewNames: Set(previewNames), scale: scale)
    }

    /// Desenha a página num contexto de `size` pontos com a origem embaixo, como os que o Quick Look entrega.
    public func draw(in context: CGContext) {
        context.saveGState()
        NSGraphicsContext.saveGraphicsState()
        defer {
            NSGraphicsContext.restoreGraphicsState()
            context.restoreGState()
        }
        // Os cartões contam de cima para baixo.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        // O papel é claro também com o Mac no escuro, então as cores do sistema saem na versão clara.
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { drawPage(in: context) }
    }

    // MARK: Imagens

    /// Quanto as imagens de um desenho ocupam na memória, no máximo: o Finder encerra uma extensão que passa do limite dele.
    static let maximumImageBytes = 64 << 20

    /// As imagens que o desenho pede, com o maior lado de cada uma em pixels.
    static func imageRequests(
        for layout: BoardCoverLayout, in package: URL, previewNames: Set<String>, scale: CGFloat
    ) -> [(id: UUID, url: URL, kind: ItemKind, side: Int)] {
        let requests = zip(layout.items, layout.itemSizes).compactMap { item, size -> (id: UUID, url: URL, kind: ItemKind, side: Int)? in
            // A foto tem a proporção do cartão; as outras o preenchem com sobra e precisam de mais pixels.
            let side = max(size.width, size.height) * layout.scale * scale * (item.kind == .image ? 1 : 2)
            let pixels = Int(min(side.rounded(.up), 4_096))
            switch item.kind {
            case .image, .video, .pdf, .book:
                guard let name = item.fileName else { return nil }
                return (item.id, package.appending(components: "Items", name), item.kind, pixels)
            case .link:
                guard let name = item.link?.previewImageFile, previewNames.contains(name) else { return nil }
                return (item.id, package.appending(components: "Previews", name), .image, pixels)
            default: return nil
            }
        }
        // Cartões empilhados pediriam a página inteira várias vezes: passando do teto, todas as imagens encolhem juntas.
        let bytes = requests.reduce(0.0) { $0 + 4 * Double($1.side) * Double($1.side) }
        let shrink = min(1, (Double(maximumImageBytes) / max(bytes, 1)).squareRoot())
        return requests.map { ($0.id, $0.url, $0.kind, max(1, Int(Double($0.side) * shrink))) }
    }

    /// As fotos, as capas e as imagens de link que aparecem, já no tamanho desenhado.
    private static func images(
        for layout: BoardCoverLayout, in package: URL, previewNames: Set<String>, scale: CGFloat
    ) async -> [UUID: CGImage] {
        var pending = imageRequests(for: layout, in: package, previewNames: previewNames, scale: scale)[...]
        // Uma mídia lenta não segura o Finder: passado o prazo, os cartões que faltam ficam só com o símbolo e o título.
        let deadline = ContinuousClock.now + .seconds(4)
        return await withTaskGroup(of: (id: UUID, image: CGImage?).self) { group in
            var images: [UUID: CGImage] = [:]
            var running = 0
            while true {
                while running < 4, ContinuousClock.now < deadline, let next = pending.popFirst() {
                    group.addTask { (next.id, await ThumbnailLoader.cgImage(for: next.url, kind: next.kind, maxPixelSize: next.side)) }
                    running += 1
                }
                guard let loaded = await group.next() else { return images }
                images[loaded.id] = loaded.image
                running -= 1
            }
        }
    }

    // MARK: Página

    private func drawPage(in context: CGContext) {
        NSColor(srgbRed: 0.867, green: 0.874, blue: 0.886, alpha: 1).setFill()
        CGRect(origin: .zero, size: size).fill()
        // Daqui em diante em pontos do mural: letras, margens e cantos são os dos cartões.
        let origin = layout.coverPoint(for: .zero)
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: layout.scale, y: layout.scale)
        for (item, size) in zip(layout.items, layout.itemSizes) {
            let frame = CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height)
            draw(item, in: frame)
            if item.hasCaptionStrip { drawCaption(of: item, in: frame) }
        }
        layout.diagrams.forEach(draw)
        for (text, size) in zip(layout.freeTexts, layout.freeTextSizes) {
            draw(text, in: CGRect(x: text.position.x, y: text.position.y, width: size.width, height: size.height))
        }
        drawInk(in: context)
    }

    private func draw(_ item: BoardItem, in frame: CGRect) {
        switch item.kind {
        case .image, .video, .pdf, .book:
            guard let image = images[item.id] else { return drawLabel(item, in: frame) }
            paper(frame, radius: item.kind == .image || item.kind == .video ? 12 : 10) {
                fill(frame, with: image)
                if item.kind == .video { drawVideoBadge(in: frame, atTop: item.hasCaptionStrip) }
            }
        case .sticky:
            // A letra e a margem crescem com o tamanho escolhido, como no mural.
            let standard = BoardLayout.cardSize(for: .sticky)
            let scale = BoardLayout.contentScale(
                width: frame.width, height: frame.height, defaultWidth: standard.width, defaultHeight: standard.height)
            let margin = min(12, 8 * scale)
            paper(frame, radius: 3, color: Self.color(of: item.stickyColor)) {
                let style = TextStyle.sticky(min(16, max(11, 13 * scale.squareRoot())))
                write(Self.styled(item.displayText, style, NSColor(white: 0, alpha: 0.9)), in: frame.insetBy(dx: margin, dy: margin))
            }
        case .text: drawNote(item, in: frame)
        case .checklist: drawChecklist(item, in: frame)
        case .table: drawTable(item, in: frame)
        case .folder:
            paper(frame.offsetBy(dx: 6, dy: 0), tag: item.colorTag) {}
            drawLabel(item, in: frame)
        case .link, .audio, .reminder, .music, .contact, .fileReference, .appLink, .plot: drawLabel(item, in: frame)
        }
    }

    // MARK: Cartões

    /// Símbolo, título e uma linha de apoio: a face dos tipos sem desenho próprio e da mídia que não pôde ser lida. Num cartão alto, uma
    /// faixa em cima leva o símbolo grande (ou, no link, a imagem ou a letra do site); num baixo, o símbolo fica pequeno sobre o título.
    private func drawLabel(_ item: BoardItem, in frame: CGRect) {
        let isTall = frame.height >= 160
        let symbol = item.appLink?.app.symbol ?? item.kind.creationSymbol
        let tint = Self.tint(of: item)
        paper(frame, tag: item.colorTag) {
            let (cover, below) = frame.divided(atDistance: isTall ? frame.height - 84 : 38, from: .minYEdge)
            if !isTall {
                drawSymbol(symbol, side: 20, tint, in: CGRect(x: frame.minX + 10, y: frame.minY + 10, width: 28, height: 24))
            } else if let image = images[item.id] {
                fill(cover, with: image)
            } else {
                let side = min(cover.width, cover.height) * 0.4
                tint.withAlphaComponent(0.16).setFill()
                cover.fill(using: .sourceOver)
                if let url = item.link?.url {
                    let letter = LinkMonogram.letter(for: WebLink.displayHost(of: url))
                    writeCentered(Self.styled(letter, .monogram(side), tint, alignment: .center), in: cover)
                } else {
                    drawSymbol(symbol, side: side, tint, in: cover)
                }
            }
            let lines = Self.lines(of: item)
            let room = below.insetBy(dx: 10, dy: isTall ? 10 : 0)
            write(lines.detail, .caption, in: write(lines.title, .title, lines: 2, in: room))
        }
    }

    private func drawNote(_ item: BoardItem, in frame: CGRect) {
        paper(frame, tag: item.colorTag) {
            let room = write(item.title, .noteTitle, lines: 2, in: frame.insetBy(dx: 13, dy: 13))
            write(Self.noteBody(item.bodyAfterMatchingTitle ?? (item.text ?? "")[...]), in: room)
        }
    }

    private func drawChecklist(_ item: BoardItem, in frame: CGRect) {
        paper(frame, tag: item.colorTag) {
            let list = item.checklistDocument
            var room = write(list.title.isEmpty ? item.title : list.title, .title, lines: 2, in: frame.insetBy(dx: 10, dy: 10))
            for section in list.sections {
                room = write(section.title, .caption, lines: 1, in: room)
                for entry in section.entries where room.height > 12 {
                    let box = CGRect(x: room.minX, y: room.minY, width: 14, height: 16)
                    if entry.isDone {
                        drawSymbol("checkmark.circle.fill", side: 12, .white, .systemBlue, in: box)
                    } else {
                        drawSymbol("circle", side: 12, .secondaryLabelColor, in: box)
                    }
                    let left = write(entry.text, .body, lines: 2, in: room.divided(atDistance: 18, from: .minXEdge).remainder)
                    room = CGRect(x: room.minX, y: left.minY, width: room.width, height: left.height)
                }
            }
        }
    }

    private func drawTable(_ item: BoardItem, in frame: CGRect) {
        guard let table = item.table else { return drawLabel(item, in: frame) }
        paper(frame, tag: item.colorTag) {
            let room = write(table.shownChart?.title ?? item.title, .title, lines: 1, in: frame.insetBy(dx: 10, dy: 10))
            let columns = min(table.columns.count, max(1, Int(room.width / 68)))
            let names = table.hasColumnNames ? 1 : 0
            let cell = CGSize(width: room.width / CGFloat(max(1, columns)), height: 18)
            for line in 0..<min(table.rows.count + names, Int(max(0, room.height) / cell.height)) {
                let y = room.minY + CGFloat(line) * cell.height
                for column in 0..<columns {
                    let text = line < names ? table.columnName(column) : table.text(row: line - names, column: column)
                    let slot = CGRect(x: room.minX + CGFloat(column) * cell.width, y: y + 2, width: cell.width - 6, height: cell.height - 2)
                    write(text, line < names ? .caption : .cell, lines: 1, in: slot)
                }
                NSColor.separatorColor.setFill()
                CGRect(x: room.minX, y: y + cell.height - 1, width: room.width, height: 0.5).fill(using: .sourceOver)
            }
        }
    }

    /// O título que a pessoa deu à foto ou ao vídeo e a legenda, numa faixa sobre a base do cartão.
    private func drawCaption(of item: BoardItem, in frame: CGRect) {
        let title = item.shownMediaTitle ?? ""
        let caption = item.caption ?? ""
        let text = NSMutableAttributedString(
            attributedString: Self.styled(title.isEmpty || caption.isEmpty ? title : title + "\n", .captionTitle))
        text.append(Self.styled(caption, .cell))
        let room = CGRect(x: frame.minX + 11, y: frame.minY, width: frame.width - 22, height: frame.height - 9)
        let height = min(Self.height(of: text, width: room.width), 42)
        let words = CGRect(x: room.minX, y: room.maxY - height, width: room.width, height: height)
        NSColor(white: 1, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: words.insetBy(dx: -6, dy: -4), xRadius: 6, yRadius: 6).fill()
        write(text, in: words)
    }

    private func drawVideoBadge(in frame: CGRect, atTop: Bool) {
        let badge = CGRect(x: frame.minX + 8, y: atTop ? frame.minY + 8 : frame.maxY - 30, width: 30, height: 22)
        NSColor(white: 0, alpha: 0.55).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 11, yRadius: 11).fill()
        drawSymbol("play.fill", side: 10, .white, in: badge)
    }

    /// O que o cartão diz: a linha principal e a de apoio.
    private static func lines(of item: BoardItem) -> (title: String, detail: String) {
        func day(_ date: Date, hasTime: Bool) -> String { date.formatted(date: .abbreviated, time: hasTime ? .shortened : .omitted) }
        switch item.kind {
        case .link: return (item.title, item.link.map { WebLink.displayHost(of: $0.url) } ?? "")
        case .reminder:
            guard let reminder = item.reminder else { break }
            return (reminder.title, reminder.dueDate.map { day($0, hasTime: reminder.dueHasTime) } ?? reminder.listTitle)
        case .contact:
            guard let contact = item.contact else { break }
            return (contact.displayName, contact.primaryEmail ?? contact.primaryPhone ?? "")
        case .fileReference: return (item.fileReference?.displayName ?? item.title, "")
        case .appLink:
            guard let link = item.appLink else { break }
            // O nome que veio do Mapas não pode aparecer fora do mapa; só o título que a pessoa escreveu.
            return (
                item.hasUnauthoredMapTitle ? link.app.displayName : item.title,
                link.event.map { day($0.start, hasTime: !$0.isAllDay) } ?? (item.hasUnauthoredMapTitle ? "" : link.app.displayName)
            )
        case .plot: return (item.title, item.plot?.expressions.joined(separator: "\n") ?? "")
        default: break
        }
        return (item.title, "")
    }

    /// O começo da nota sem a marcação do Markdown: subtítulos em destaque, itens com marcador e o resto corrido.
    private static func noteBody(_ text: Substring) -> NSAttributedString {
        let fold = NoteFolding.unfolded(String(text.prefix(4_000)))
        let body = NSMutableAttributedString()
        for block in ReadingBlock.blocks(for: fold, state: StretchState(document: fold.document)) {
            var style = TextStyle.body
            var marker = ""
            switch block.kind {
            case .heading: style = .title
            case .listItem(let kind, let depth):
                marker = String(repeating: "   ", count: min(depth, 6))
                switch kind {
                case .bullet: marker += "•  "
                case .ordered(let number): marker += "\(number).  "
                case .task(let isDone): marker += isDone ? "✓  " : "○  "
                case nil: marker += "   "
                }
            case .image, .thematicBreak: continue
            case .paragraph, .blockQuote, .codeBlock, .table: break
            }
            body.append(styled(marker + block.plainText + "\n", style))
        }
        return body
    }

    // MARK: Textos livres, diagramas e tinta

    private func draw(_ text: BoardFreeText, in frame: CGRect) {
        let alignment: NSTextAlignment =
            switch text.alignment {
            case .leading: .left
            case .trailing: .right
            case .center, nil: .center
            }
        writeCentered(Self.styled(text.text, .freeText, alignment: alignment), in: frame)
    }

    private func draw(_ board: BoardDiagram) {
        let frames = Dictionary(
            board.diagram.nodes.map { node in
                // O menor nó que o app desenha.
                (
                    node.id,
                    CGRect(
                        x: board.position.x + node.x, y: board.position.y + node.y, width: max(40, node.width), height: max(40, node.height)
                    )
                )
            }, uniquingKeysWith: { first, _ in first })
        let lines = NSBezierPath()
        lines.lineWidth = 2
        for edge in board.diagram.edges {
            guard let from = frames[edge.source], let to = frames[edge.target] else { continue }
            lines.move(to: CGPoint(x: from.midX, y: from.midY))
            lines.line(to: CGPoint(x: to.midX, y: to.midY))
            guard edge.arrow else { continue }
            let middle = CGPoint(x: (from.midX + to.midX) / 2, y: (from.midY + to.midY) / 2)
            let angle = atan2(to.midY - from.midY, to.midX - from.midX)
            lines.move(to: CGPoint(x: middle.x - 10 * cos(angle - 0.5), y: middle.y - 10 * sin(angle - 0.5)))
            lines.line(to: middle)
            lines.line(to: CGPoint(x: middle.x - 10 * cos(angle + 0.5), y: middle.y - 10 * sin(angle + 0.5)))
        }
        NSColor.labelColor.setStroke()
        lines.stroke()
        for node in board.diagram.nodes {
            guard let frame = frames[node.id] else { continue }
            let shape =
                switch node.shape {
                case .rectangle: NSBezierPath(roundedRect: frame, xRadius: 4, yRadius: 4)
                case .circle: NSBezierPath(ovalIn: frame)
                case .diamond: Self.diamond(in: frame)
                }
            (Self.color(node.style.fill) ?? .white).setFill()
            shape.fill()
            (Self.color(node.style.stroke) ?? .labelColor).setStroke()
            shape.stroke()
            let label = NSMutableAttributedString(
                attributedString: Self.styled(node.label, .body, Self.color(node.style.color) ?? .labelColor, alignment: .center))
            label.addAttribute(.font, value: NSFont.systemFont(ofSize: node.fontSize), range: NSRange(location: 0, length: label.length))
            writeCentered(label, in: frame)
        }
    }

    private static func diamond(in frame: CGRect) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: frame.midX, y: frame.minY))
        path.line(to: CGPoint(x: frame.maxX, y: frame.midY))
        path.line(to: CGPoint(x: frame.midX, y: frame.maxY))
        path.line(to: CGPoint(x: frame.minX, y: frame.midY))
        path.close()
        return path
    }

    /// Como no mural: o marca-texto fica por baixo e escurece o papel, e o lápis e o marcador ficam por cima de tudo.
    private func drawInk(in context: CGContext) {
        for isHighlighter in [true, false] {
            context.setBlendMode(isHighlighter ? .multiply : .normal)
            context.setAlpha(isHighlighter ? 0.35 : 1)
            context.setLineCap(isHighlighter ? .square : .round)
            context.setLineJoin(.round)
            for stroke in layout.strokes where (stroke.tool == .highlighter) == isHighlighter {
                var points = InkGeometry.smoothed(stroke.points).map { CGPoint(x: $0.x, y: $0.y) }
                // Um toque só vira um pingo da largura do traço.
                if points.count == 1 { points += points }
                context.addLines(between: points)
                context.setStrokeColor(Self.color(stroke.color).cgColor)
                // Muito reduzida, a linha fina não some.
                context.setLineWidth(max(stroke.width, 0.75 / layout.scale))
                context.strokePath()
            }
        }
    }

    // MARK: Peças

    /// O papel do cartão com a sombra e, recortado nele, o conteúdo.
    private func paper(_ frame: CGRect, radius: CGFloat = 10, color: NSColor = .white, tag: TagColor? = nil, content: () -> Void) {
        // A mesma forma um pouco abaixo: a sombra do sistema viraria uma imagem por cartão na prévia, que é um PDF.
        NSColor(white: 0, alpha: 0.1).setFill()
        NSBezierPath(roundedRect: frame.offsetBy(dx: 0, dy: 1.5), xRadius: radius, yRadius: radius).fill()
        let shape = NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius)
        color.setFill()
        shape.fill()
        if let tag {
            Self.color(of: tag).withAlphaComponent(0.18).setFill()
            shape.fill()
        }
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        content()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// A imagem cobre o quadro inteiro; o que passa da proporção dele é cortado.
    private func fill(_ frame: CGRect, with image: CGImage) {
        let scale = max(frame.width / CGFloat(image.width), frame.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: frame).addClip()
        NSImage(cgImage: image, size: size).draw(
            in: CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high.rawValue])
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Um símbolo do sistema no meio do quadro, com uma cor por camada dele.
    private func drawSymbol(_ name: String, side: CGFloat, _ colors: NSColor..., in frame: CGRect) {
        // Com uma cor só, o sistema grava no PDF da prévia um quadrado cheio no lugar do símbolo; repetida, ela sai certa.
        let palette = colors.count == 1 ? colors + colors : colors
        let style = NSImage.SymbolConfiguration(pointSize: side, weight: .regular).applying(.init(paletteColors: palette))
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return }
        let size = symbol.size
        symbol.draw(
            in: CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// As letras dos cartões do app.
    private enum TextStyle: Equatable {
        case noteTitle, title, body, caption, captionTitle, cell, freeText
        case sticky(CGFloat)
        case monogram(CGFloat)

        var font: NSFont {
            switch self {
            case .noteTitle: Self.system(17, .bold, .serif)
            case .title: .systemFont(ofSize: 14, weight: .semibold)
            case .body: .systemFont(ofSize: 13)
            case .captionTitle: .systemFont(ofSize: 11, weight: .semibold)
            case .caption, .cell: .systemFont(ofSize: 11)
            case .sticky(let size): Self.system(size, .medium, .rounded)
            case .monogram(let size): Self.system(size, .semibold, .rounded)
            case .freeText: .systemFont(ofSize: BoardLayout.freeTextFontSize)
            }
        }

        private static func system(_ size: CGFloat, _ weight: NSFont.Weight, _ design: NSFontDescriptor.SystemDesign) -> NSFont {
            let font = NSFont.systemFont(ofSize: size, weight: weight)
            return font.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? font
        }
    }

    private static func styled(
        _ text: String, _ style: TextStyle, _ color: NSColor? = nil, alignment: NSTextAlignment = .natural
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        // Nenhum cartão mostra mais que isto, e um texto de megabytes não segura o desenho.
        return NSAttributedString(
            string: String(text.prefix(4_000)),
            attributes: [
                .font: style.font, .paragraphStyle: paragraph,
                .foregroundColor: color ?? (style == .caption ? .secondaryLabelColor : .labelColor),
            ])
    }

    /// Escreve a partir do alto de `room`, com reticências no que não cabe, e devolve o espaço que sobrou embaixo.
    @discardableResult
    private func write(_ text: String, _ style: TextStyle, lines: Int = 100, in room: CGRect) -> CGRect {
        let font = style.font
        let limit = ((font.ascender - font.descender + font.leading).rounded(.up) + 1) * CGFloat(lines)
        return write(Self.styled(text, style), in: room, height: min(room.height, limit))
    }

    @discardableResult
    private func write(_ text: NSAttributedString, in room: CGRect, height: CGFloat? = nil) -> CGRect {
        let limit = CGSize(width: room.width, height: height ?? room.height)
        guard text.length > 0, limit.width > 0, limit.height > 8 else { return room }
        let height = Self.height(of: text, width: limit.width)
        // O corte com reticências só entra quando falta espaço: ligado, ele conta linhas mais altas e some com a última mesmo se ela cabe.
        let options: NSString.DrawingOptions = height > limit.height ? .truncatesLastVisibleLine : []
        text.draw(with: CGRect(origin: room.origin, size: limit), options: options.union(Self.measuring))
        let used = min(height, limit.height) + 4
        return CGRect(x: room.minX, y: room.minY + used, width: room.width, height: max(0, room.height - used))
    }

    /// No meio do quadro, na vertical, com a margem do texto livre.
    private func writeCentered(_ text: NSAttributedString, in frame: CGRect) {
        let room = frame.insetBy(dx: min(8, frame.width / 4), dy: 0)
        let spare = max(0, room.height - Self.height(of: text, width: room.width))
        write(text, in: CGRect(x: room.minX, y: room.minY + spare / 2, width: room.width, height: room.height - spare / 2))
    }

    /// A entrelinha da letra, como no app: sem ela cada linha do texto livre sai 1 ponto mais alta, e um texto longo passa da caixa.
    private static let measuring: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    private static func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        text.boundingRect(with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude), options: measuring).height.rounded(.up)
    }

    // MARK: Cores

    private static func color(_ color: InkColor) -> NSColor {
        NSColor(
            srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255, blue: CGFloat(color.blue) / 255,
            alpha: CGFloat(color.alpha) / 255)
    }

    private static func color(_ hex: String?) -> NSColor? { hex.flatMap(InkColor.init(hex:)).map(color) }

    private static func color(of sticky: StickyColor?) -> NSColor {
        switch sticky {
        case .yellow, nil: NSColor(srgbRed: 1, green: 0.93, blue: 0.62, alpha: 1)
        case .pink: NSColor(srgbRed: 0.99, green: 0.84, blue: 0.88, alpha: 1)
        case .orange: NSColor(srgbRed: 0.98, green: 0.45, blue: 0.33, alpha: 1)
        case .blue: NSColor(srgbRed: 0.82, green: 0.9, blue: 0.99, alpha: 1)
        case .green: NSColor(srgbRed: 0.83, green: 0.94, blue: 0.8, alpha: 1)
        }
    }

    /// A cor do símbolo: a do app de onde o cartão vem ou, no link, a do endereço.
    private static func tint(of item: BoardItem) -> NSColor {
        switch item.kind {
        case .link:
            NSColor(
                hue: LinkMonogram.hue(for: item.link.map { WebLink.displayHost(of: $0.url) } ?? ""), saturation: 0.55, brightness: 0.7,
                alpha: 1)
        case .appLink:
            switch item.appLink?.app {
            case .maps: .systemGreen
            case .calendar: .systemRed
            case .weather: .systemBlue
            case .shortcuts: .systemIndigo
            case .notes: .systemYellow
            case .books, nil: .systemOrange
            }
        case .music: .systemPink
        case .reminder: .systemOrange
        case .audio, .plot: .systemBlue
        case .image, .video, .pdf, .book, .text, .sticky, .checklist, .contact, .fileReference, .table, .folder: .systemGray
        }
    }

    private static func color(of tag: TagColor) -> NSColor {
        switch tag {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .gray: .systemGray
        }
    }
}

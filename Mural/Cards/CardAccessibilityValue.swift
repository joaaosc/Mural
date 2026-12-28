import Foundation
import MuralKit

extension MusicSnapshot {
    /// Apenas o tipo do item; o título fica por conta do rótulo do cartão, sem ler metadados legados de catálogo.
    var spokenDetails: [String] {
        [kind.displayName]
    }
}

extension ContactSnapshot {
    /// A organização e o telefone ou e-mail; "Contato" e o nome ficam por conta do rótulo do cartão.
    var spokenDetails: [String] {
        var parts: [String] = []
        if let organization, !organization.isEmpty, organization != displayName { parts.append(organization) }
        if let reach = primaryPhone ?? primaryEmail { parts.append(reach) }
        return parts
    }
}

/// Em que ponto está a prévia de vídeo ao passar o ponteiro: parada, abrindo ou já tocando.
enum VideoPreviewPhase: Equatable {
    case idle, loading, ready

    /// O que a voz diz da prévia; nada quando ela está parada.
    var spokenText: String? {
        switch self {
        case .idle: nil
        case .loading: String(localized: "prévia carregando", comment: "Fala do estado da prévia de vídeo no cartão")
        case .ready: String(localized: "prévia pronta", comment: "Fala do estado da prévia de vídeo no cartão")
        }
    }
}

/// O valor de acessibilidade de um cartão: o que o desenho mostra e o rótulo (o título) não diz. Sem o valor, a voz
/// leria só o título, sem a contagem da pasta, o prazo do lembrete ou o artista.
enum CardAccessibilityValue {
    /// O rótulo do cartão: o título; no livro, "Livro, <título>, de <autor>" (o autor só quando o cartão o guarda: o livro de arquivo
    /// não guarda); no contato, "Contato, <nome>"; foto ou vídeo sem título (a pessoa o tirou) "Foto" ou "Vídeo".
    static func label(for item: BoardItem) -> String {
        switch item.kind {
        case .contact:
            return String(localized: "Contato, \(item.title)", comment: "Rótulo falado do cartão de contato. O valor é o nome.")
        case .book:
            return String(localized: "Livro, \(item.title)", comment: "Rótulo falado do cartão de livro. O valor é o título.")
        case .appLink:
            guard let snapshot = item.appLink else { return item.title }
            guard snapshot.app == .books else { return name(for: item) }
            guard let author = snapshot.book?.author else {
                return String(localized: "Livro, \(item.title)", comment: "Rótulo falado do cartão de livro. O valor é o título.")
            }
            return String(
                localized: "Livro, \(item.title), de \(author)",
                comment: "Rótulo falado do cartão de livro. Os valores são o título e o autor.")
        default:
            return name(for: item)
        }
    }

    /// O nome visível de um cartão: o título; foto ou vídeo sem título (a pessoa o tirou) "Foto" ou "Vídeo". Cartões de outros tipos
    /// sem título seguem vazios. Lugar do Mapas sem nome da pessoa: o rótulo genérico, porque o título guardado pode ter vindo do
    /// MapKit e ele só aparece com o mapa à vista (Anexo 6 §2.4).
    static func name(for item: BoardItem) -> String {
        item.hasUnauthoredMapTitle ? unnamedMapPlace : name(kind: item.kind, title: item.title)
    }

    static var unnamedMapPlace: String {
        String(localized: "Lugar no Mapas", comment: "Rótulo genérico de um lugar do Mapas sem nome dado pela pessoa")
    }

    static func name(kind: ItemKind, title: String) -> String {
        guard title.isEmpty else { return title }
        switch kind {
        case .image: return String(localized: "Foto", comment: "Nome de um cartão de foto sem título")
        case .video: return String(localized: "Vídeo", comment: "Nome de um cartão de vídeo sem título")
        case .table, .plot: return kind.creationTitle
        default: return title
        }
    }

    /// Partes separadas por vírgula; vazio quando o cartão não tem nada além do título. `childCount` só vale para pasta.
    static func text(
        for item: BoardItem, childCount: Int = 0, videoPreview: VideoPreviewPhase = .idle,
        audioDuration: TimeInterval? = nil, isTargetMissing: Bool = false, now: Date = .now, calendar: Calendar = .current,
        weather: WeatherCardData? = nil, weatherStatus: WeatherStatus = .loading, accessNotice: String? = nil, locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        var parts: [String] = []
        if let caption = item.caption, !caption.isEmpty { parts.append(caption) }
        switch item.kind {
        case .link:
            if let site = item.link?.displaySiteName, !site.isEmpty { parts.append(site) }
        case .folder:
            parts.append(String(localized: "\(childCount) itens", comment: "Quantos itens há numa pasta; o valor é a contagem"))
        case .reminder:
            if let due = item.reminder?.dueDescription(now: now, calendar: calendar) {
                parts.append(
                    due.isOverdue
                        ? String(
                            localized: "Atrasado, prazo: \(due.text)",
                            comment: "Fala do prazo vencido de um lembrete. O valor é a data, como Hoje, 14:00.")
                        : String(
                            localized: "Prazo: \(due.text)",
                            comment: "Fala do prazo de um lembrete. O valor é a data, como Amanhã, 09:00."))
            }
            if item.reminder?.isMissing == true {
                parts.append(String(localized: "apagado no Lembretes", comment: "Fala: o lembrete foi apagado no app Lembretes da Apple"))
            }
            if item.reminder?.isDetached == true { parts.append(Self.importedText) }
            if item.reminder?.isDetached == false, let accessNotice { parts.append(accessNotice.lowercasedFirst) }
        case .music:
            parts += item.music?.spokenDetails ?? []
        case .contact:
            parts += item.contact?.spokenDetails ?? []
        case .fileReference:
            parts += item.fileReference?.spokenDetails ?? []
        case .appLink:
            if let snapshot = item.appLink, snapshot.app == .calendar, let event = snapshot.event {
                parts += CalendarEventFormat.spokenParts(event, locale: locale, timeZone: timeZone)
                if event.identifier.isEmpty { parts.append(Self.importedText) }
                if !event.identifier.isEmpty, let accessNotice { parts.append(accessNotice.lowercasedFirst) }
            } else {
                parts += item.appLink?.spokenDetails ?? []
            }
            if let snapshot = item.appLink, snapshot.app == .weather {
                let city = snapshot.place?.name ?? snapshot.displayName
                parts.append(weather.map { WeatherFormat.spoken($0, city: city) } ?? WeatherFormat.spoken(weatherStatus, city: city))
            }
        case .plot:
            if let plot = item.plot { parts += PlotCurves.spokenParts(of: plot) }
        case .table:
            // Sem título o rótulo já é "Tabela" (`name(kind:title:)`).
            if !item.title.isEmpty { parts.append(ItemKind.table.creationTitle) }
            if let table = item.table, let chart = table.shownChart {
                parts += TableChart.spokenParts(of: table, chart)
            } else {
                parts += item.table.map(TableCard.sizeParts(of:)) ?? []
            }
        case .audio:
            parts.append(String(localized: "Áudio", comment: "Fala do tipo do cartão de áudio"))
            if let audioDuration { parts.append(NowPlayingTime.spoken(audioDuration)) }
        case .video:
            // Sem título o rótulo já é "Vídeo" (`label(for:)`): dizê-lo de novo repetiria.
            if !item.title.isEmpty { parts.append(String(localized: "Vídeo", comment: "Fala do tipo do cartão de vídeo")) }
            if let preview = videoPreview.spokenText { parts.append(preview) }
        default:
            break
        }
        if isTargetMissing, [.image, .video, .pdf, .audio, .book].contains(item.kind) {
            parts.append(String(localized: "arquivo não encontrado", comment: "Fala: o arquivo do cartão sumiu do Mac"))
        }
        if let color = item.colorTag {
            parts.append(String(localized: "Cor: \(color.displayName)", comment: "Fala da cor do cartão. O valor é o nome da cor."))
        }
        if !item.tags.isEmpty { parts.append(tagsText(item.tags)) }
        return parts.joined(separator: ", ")
    }

    /// "Etiquetas: A, B": o mesmo texto vai no valor do cartão e no rótulo da fileira de cápsulas.
    static func tagsText(_ tags: [String]) -> String {
        String(
            localized: "Etiquetas: \(tags.joined(separator: ", "))",
            comment: "Fala das etiquetas do cartão. O valor é a lista, separada por vírgulas.")
    }

    /// "importado": lembrete ou evento que virou cópia solta, sem o app de origem.
    private static var importedText: String {
        String(localized: "importado", comment: "Fala: o lembrete ou evento é uma cópia, já sem ligação com o app de origem")
    }
}

extension String {
    /// "Sem acesso ao Lembretes" no meio de uma lista falada: "sem acesso ao Lembretes".
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

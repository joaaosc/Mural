import Foundation
import MuralKit

extension MusicSnapshot {
    /// O tipo e o artista, na ordem em que a voz os lê; o título fica por conta do rótulo do cartão.
    var spokenDetails: [String] {
        var parts = [kind.displayName]
        if let subtitle, !subtitle.isEmpty { parts.append(subtitle) }
        return parts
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
        case .loading: "prévia carregando"
        case .ready: "prévia pronta"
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
            return "Contato, \(item.title)"
        case .book:
            return "Livro, \(item.title)"
        case .appLink:
            guard let snapshot = item.appLink, snapshot.app == .books else { return item.title }
            guard let author = snapshot.book?.author else { return "Livro, \(item.title)" }
            return "Livro, \(item.title), de \(author)"
        default:
            return name(for: item)
        }
    }

    /// O nome visível de um cartão: o título; foto ou vídeo sem título (a pessoa o tirou) "Foto" ou "Vídeo". Cartões de outros tipos
    /// sem título seguem vazios.
    static func name(for item: BoardItem) -> String { name(kind: item.kind, title: item.title) }

    static func name(kind: ItemKind, title: String) -> String {
        guard title.isEmpty else { return title }
        switch kind {
        case .image: return "Foto"
        case .video: return "Vídeo"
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
            parts.append(childCount == 1 ? "1 item" : "\(childCount) itens")
        case .reminder:
            if let due = item.reminder?.dueDescription(now: now, calendar: calendar) {
                parts.append(due.isOverdue ? "Atrasado, prazo: \(due.text)" : "Prazo: \(due.text)")
            }
            if item.reminder?.isMissing == true { parts.append("apagado no Lembretes") }
            if item.reminder?.isDetached == true { parts.append("importado") }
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
                if event.identifier.isEmpty { parts.append("importado") }
                if !event.identifier.isEmpty, let accessNotice { parts.append(accessNotice.lowercasedFirst) }
            } else {
                parts += item.appLink?.spokenDetails ?? []
            }
            if let snapshot = item.appLink, snapshot.app == .weather {
                let city = snapshot.place?.name ?? snapshot.displayName
                parts.append(weather.map { WeatherFormat.spoken($0, city: city) } ?? WeatherFormat.spoken(weatherStatus, city: city))
            }
        case .audio:
            parts.append("Áudio")
            if let audioDuration { parts.append(NowPlayingTime.spoken(audioDuration)) }
        case .video:
            // Sem título o rótulo já é "Vídeo" (`label(for:)`): dizê-lo de novo repetiria.
            if !item.title.isEmpty { parts.append("Vídeo") }
            if let preview = videoPreview.spokenText { parts.append(preview) }
        default:
            break
        }
        if isTargetMissing, [.image, .video, .pdf, .audio, .book].contains(item.kind) { parts.append("arquivo não encontrado") }
        if let color = item.colorTag { parts.append("Cor: \(color.displayName)") }
        if !item.tags.isEmpty { parts.append(tagsText(item.tags)) }
        return parts.joined(separator: ", ")
    }

    /// "Etiquetas: A, B": o mesmo texto vai no valor do cartão e no rótulo da fileira de cápsulas.
    static func tagsText(_ tags: [String]) -> String {
        "Etiquetas: \(tags.joined(separator: ", "))"
    }
}

extension String {
    /// "Sem acesso ao Lembretes" no meio de uma lista falada: "sem acesso ao Lembretes".
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

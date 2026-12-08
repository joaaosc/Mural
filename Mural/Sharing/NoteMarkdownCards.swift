import Foundation
import MuralKit

/// O texto de um cartão embutido numa nota exportada: o prefixo de bloco (`> ` ou `- [ ] `) separado do texto em linha, que o PDF
/// reaproveita sem o prefixo. Todo campo livre passa por `NoteMarkdownExport.escaped`; link só com endereço seguro.
enum NoteMarkdownCards {
    struct Parts: Equatable {
        /// `"> "` para música, link e contato; `"- [ ] "` ou `"- [x] "` para lembrete.
        let prefix: String
        let text: String

        var line: String { prefix + text }
    }

    private static let separator = " · "
    private static let dash = " — "

    /// `title` é o título já escolhido pela exportação (o do cartão; a linha da nota perde `]`).
    static func parts(for card: EmbeddedCard, title: String) -> Parts {
        switch card {
        case .music(let music): Parts(prefix: "> ", text: text(music, title: title))
        case .reminder(let reminder): Parts(prefix: reminder.isCompleted ? "- [x] " : "- [ ] ", text: text(reminder, title: title))
        case .link(let link): Parts(prefix: "> ", text: text(link, title: title))
        case .contact(let contact): Parts(prefix: "> ", text: text(contact))
        }
    }

    /// A linha inteira, no formato que o `NoteMarkdownExport` pede.
    static func line(for card: EmbeddedCard, title: String) -> String {
        parts(for: card, title: title).line
    }

    // MARK: Por tipo

    private static func text(_ music: MusicSnapshot, title: String) -> String {
        let name = NoteMarkdownExport.escaped(title)
        var head = "**\(music.kind.displayName)**\(separator)"
        if let url = music.url, ExternalURLPolicy.isAppleMusicWebLink(url) {
            head += "[\(name)](\(NoteMarkdownExport.linkDestination(for: url)))"
        } else {
            head += name
        }
        // Artista, álbum (só da faixa), ano e a duração ou a quantidade de faixas, sem repetir o nome do tipo.
        let details =
            [music.subtitle, music.albumTitle.flatMap { music.kind == .song ? $0 : nil }]
            .compactMap { $0.map(NoteMarkdownExport.escaped) }
            + [music.releaseYear, music.detailValue].compactMap { $0 }
        return head + joined(details)
    }

    private static func text(_ reminder: ReminderSnapshot, title: String) -> String {
        var details: [String] = []
        if let due = reminder.dueDate {
            // Data absoluta: "Hoje" e "Amanhã" perdem o sentido num arquivo guardado.
            let formatted = due.formatted(date: .numeric, time: reminder.dueHasTime ? .shortened : .omitted)
            details.append(
                String(
                    localized: "até \(formatted)",
                    comment: "Prazo de um lembrete embutido numa nota exportada (Markdown ou PDF). O valor é a data/hora formatada."))
        }
        let list = NoteMarkdownExport.escaped(reminder.listTitle)
        if !list.isEmpty {
            details.append(
                String(
                    localized: "lista \(list)",
                    comment: "Nome da lista de um lembrete embutido numa nota exportada (Markdown ou PDF). O valor é o título da lista."))
        }
        return NoteMarkdownExport.escapingLeadingMarker(of: NoteMarkdownExport.escaped(title))
            + (details.isEmpty ? "" : dash + details.joined(separator: ", "))
    }

    private static func text(_ link: LinkInfo, title: String) -> String {
        let name = NoteMarkdownExport.escaped(title)
        let label = String(localized: "Link", comment: "Rótulo de um cartão de link embutido numa nota exportada (Markdown ou PDF)")
        var head = "**\(label)**\(separator)"
        if WebLink.isWeb(link.url) {
            head += "[\(name)](\(NoteMarkdownExport.linkDestination(for: WebLink.removingTrackingParameters(from: link.url))))"
        } else {
            head += name
        }
        let site = NoteMarkdownExport.escaped(link.displaySiteName)
        return head + (site.isEmpty ? "" : dash + site)
    }

    private static func text(_ contact: ContactSnapshot) -> String {
        let name = contact.displayName
        var details: [String] = []
        if let organization = contact.organization.map(NoteMarkdownExport.escaped), !organization.isEmpty,
            organization != NoteMarkdownExport.escaped(name)
        {
            details.append(organization)
        }
        if let phone = contact.primaryPhone.map(NoteMarkdownExport.escaped), !phone.isEmpty { details.append(phone) }
        if let email = contact.primaryEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            let label = NoteMarkdownExport.escaped(email)
            // mailto é o único esquema aceito; endereço que não vira URL fica só como texto.
            if let url = URL(string: "mailto:\(email)"), url.scheme == "mailto" {
                details.append("[\(label)](\(NoteMarkdownExport.linkDestination(for: url)))")
            } else {
                details.append(label)
            }
        }
        let label = String(localized: "Contato", comment: "Rótulo de um cartão de contato embutido numa nota exportada (Markdown ou PDF)")
        return "**\(label)**\(separator)\(NoteMarkdownExport.escaped(name))" + joined(details)
    }

    /// `" — a · b"` para uma lista não vazia, senão nada.
    private static func joined(_ details: [String]) -> String {
        let parts = details.filter { !$0.isEmpty }
        return parts.isEmpty ? "" : dash + parts.joined(separator: separator)
    }
}

// MARK: Completar a música

extension NoteMarkdownCards {
    /// Completa as músicas pobres da nota (sem artista, mas com id do catálogo, ou um endereço do Apple Music sozinho no parágrafo)
    /// consultando o catálogo, com prazo por consulta. Devolve só o que chegou, por snapshot original. Nunca pede permissão e não
    /// consulta sem ela; falha, prazo estourado ou item que não existe deixam a música como estava.
    static func completedMusic(
        in item: BoardItem, using music: any MusicProviding, limit: Duration = .seconds(3), totalLimit: Duration = .seconds(6)
    ) async -> [MusicSnapshot: MusicSnapshot] {
        guard music.access == .granted else { return [:] }
        var completed: [MusicSnapshot: MusicSnapshot] = [:]
        let start = ContinuousClock.now
        for poor in NoteMarkdownExport.musicSnapshots(in: item)
        where poor.catalogID != nil && (poor.subtitle ?? "").isEmpty {
            // Teto total: com muitas músicas lentas a pessoa não espera o painel por minutos; as que faltam ficam como estão.
            if ContinuousClock.now - start >= totalLimit { break }
            if let found = await runWithDeadline(limit, { try? await music.lookup(poor) }), let found {
                completed[poor] = found
            }
        }
        return completed
    }
}

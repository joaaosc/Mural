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
    static func parts(for card: EmbeddedCard, title: String, forMarkdown: Bool = false) -> Parts {
        switch card {
        case .music(let music): Parts(prefix: "> ", text: text(music, title: title, forMarkdown: forMarkdown))
        case .reminder(let reminder):
            Parts(prefix: reminder.isCompleted ? "- [x] " : "- [ ] ", text: text(reminder, title: title, forMarkdown: forMarkdown))
        case .link(let link): Parts(prefix: "> ", text: text(link, title: title, forMarkdown: forMarkdown))
        case .contact(let contact): Parts(prefix: "> ", text: text(contact, forMarkdown: forMarkdown))
        }
    }

    /// A linha inteira, no formato que o `NoteMarkdownExport` pede.
    static func line(for card: EmbeddedCard, title: String) -> String {
        parts(for: card, title: title, forMarkdown: true).line
    }

    /// Dentro de um parágrafo ou tabela, o estado da tarefa precisa sobreviver sem abrir outra lista.
    static func inlineText(for card: EmbeddedCard, title: String) -> String {
        let parts = parts(for: card, title: title, forMarkdown: true)
        guard case .reminder(let reminder) = card else { return parts.text }
        return (reminder.isCompleted ? "☑ " : "☐ ") + parts.text
    }

    // MARK: Por tipo

    private static func text(_ music: MusicSnapshot, title: String, forMarkdown: Bool) -> String {
        let name = NoteMarkdownExport.escaped(title)
        var head = "**\(music.kind.displayName)**\(separator)"
        if let url = music.url, ExternalURLPolicy.isAppleMusicWebLink(url) {
            head += "[\(name)](\(NoteMarkdownExport.linkDestination(for: WebLink.removingTrackingParameters(from: url))))"
        } else {
            head += name
        }
        var details =
            [music.subtitle, music.albumTitle.flatMap { music.kind == .song ? $0 : nil }]
            .compactMap { $0.map(NoteMarkdownExport.escaped) }
        let date = forMarkdown ? music.releaseDate.map(NoteMarkdownExport.escaped) : music.releaseYear
        details += [date, music.detailValue].compactMap { $0 }
        if forMarkdown, music.kind == .playlist, let count = music.trackCount, count >= 0 {
            details.append(String(localized: "\(count) faixas", comment: "Quantidade de faixas da playlist exportada."))
        }
        return head + joined(details)
    }

    private static func text(_ reminder: ReminderSnapshot, title: String, forMarkdown: Bool) -> String {
        let name = NoteMarkdownExport.escapingLeadingMarker(of: NoteMarkdownExport.escaped(title))
        if forMarkdown { return name }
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
        return details.isEmpty ? name : name + dash + details.joined(separator: ", ")
    }

    private static func text(_ link: LinkInfo, title: String, forMarkdown: Bool) -> String {
        let name = NoteMarkdownExport.escaped(title)
        let label = String(localized: "Link", comment: "Rótulo de um cartão de link embutido numa nota exportada (Markdown ou PDF)")
        var head = "**\(label)**\(separator)"
        if let address = WebLink.removingCredentials(from: link.url) {
            head += "[\(name)](\(NoteMarkdownExport.linkDestination(for: WebLink.removingTrackingParameters(from: address))))"
        } else {
            head += name
        }
        let site = NoteMarkdownExport.escaped(link.displaySiteName)
        var details = [site]
        if forMarkdown, let summary = link.summary.map(NoteMarkdownExport.escaped), summary != site, summary != name {
            details.append(summary)
        }
        return head + joined(details)
    }

    private static func text(_ contact: ContactSnapshot, forMarkdown: Bool) -> String {
        let name = contact.displayName
        let label = String(localized: "Contato", comment: "Rótulo de um cartão de contato embutido numa nota exportada (Markdown ou PDF)")
        let heading = "**\(label)**\(separator)\(NoteMarkdownExport.escaped(name))"
        guard !forMarkdown else { return heading }
        var details: [String] = []
        if let organization = contact.organization.map(NoteMarkdownExport.escaped), !organization.isEmpty,
            organization != NoteMarkdownExport.escaped(name)
        {
            details.append(organization)
        }
        if let phone = contact.primaryPhone.map(NoteMarkdownExport.escaped), !phone.isEmpty { details.append(phone) }
        if let email = contact.primaryEmail, !email.isEmpty {
            let address = NoteMarkdownExport.escaped(email)
            if let url = ContactDialing.mailURL(email) {
                details.append("[\(address)](\(NoteMarkdownExport.linkDestination(for: url)))")
            } else {
                details.append(address)
            }
        }
        return heading + joined(details)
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
        in item: BoardItem, using music: any MusicProviding, limit: Duration = .seconds(3), totalLimit: Duration = .seconds(6),
        isAllowed: @escaping @MainActor () -> Bool = { true }
    ) async -> [MusicSnapshot: MusicSnapshot] {
        guard !Task.isCancelled, isAllowed(), music.access == .granted else { return [:] }
        var completed: [MusicSnapshot: MusicSnapshot] = [:]
        let start = ContinuousClock.now
        for poor in NoteMarkdownExport.musicSnapshots(in: item)
        where poor.kind != .station && poor.catalogID != nil && (poor.subtitle ?? "").allSatisfy(\.isWhitespace) {
            // Teto total: com muitas músicas lentas a pessoa não espera o painel por minutos; as que faltam ficam como estão.
            let remaining = totalLimit - (ContinuousClock.now - start)
            guard !Task.isCancelled, isAllowed(), remaining > .zero, limit > .zero else { break }
            let result = await runWithDeadline(min(remaining, limit)) { () -> MusicSnapshot? in
                guard !Task.isCancelled, isAllowed(), music.access == .granted else { return nil }
                return try? await music.lookup(poor)
            }
            guard let result, var found = result else { continue }
            // A consulta só completa os dados ausentes. O cartão pode guardar uma edição diferente do catálogo atual.
            found.albumTitle = poor.albumTitle ?? found.albumTitle
            found.releaseDate = poor.releaseDate ?? found.releaseDate
            found.duration = poor.duration ?? found.duration
            found.trackCount = poor.trackCount ?? found.trackCount
            found.url = poor.url ?? found.url
            completed[poor] = found
        }
        return completed
    }
}

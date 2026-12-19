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
        if let original = music.url, let url = WebLink.removingCredentials(from: original), ExternalURLPolicy.isAppleMusicWebLink(url) {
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

extension NoteMarkdownCards {
    /// Só reaproveita dados de referências presentes nesta nota. Nunca procura em outros murais ou no catálogo.
    struct MusicReferences {
        private struct Key: Hashable {
            let kind: MusicItemKind
            let id: String
            let storefront: String?

            init?(_ music: MusicSnapshot) {
                guard let id = music.catalogID, !id.isEmpty else { return nil }
                if let url = music.url, let link = AppleMusicLink.snapshot(from: url) {
                    guard link.kind == music.kind, link.catalogID == id else { return nil }
                    if let store = music.storefront, let country = link.storefront, store.lowercased() != country { return nil }
                }
                self.id = id
                kind = music.kind
                storefront = music.storefront?.lowercased()
            }
        }

        private var references: [Key: MusicSnapshot] = [:]

        init(in note: BoardItem) {
            var ambiguous: Set<Key> = []
            for music in NoteMarkdownExport.musicSnapshots(in: note) {
                guard let key = Key(music), !ambiguous.contains(key), let artist = music.subtitle,
                    !artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { continue }
                if let other = references[key], other.subtitle != artist || other.title != music.title {
                    // Não atribuir à faixa o artista ou o título de uma referência conflitante.
                    ambiguous.insert(key)
                    references[key] = nil
                } else {
                    references[key] = music
                }
            }
        }

        func resolve(_ card: EmbeddedCard) -> EmbeddedCard {
            guard case .music(let music) = card else { return card }
            return .music(resolve(music))
        }

        func resolve(_ source: MusicSnapshot) -> MusicSnapshot {
            var music = source
            if let key = Key(source), let saved = references[key] {
                if (music.subtitle ?? "").allSatisfy(\.isWhitespace) { music.subtitle = saved.subtitle }
                music.albumTitle = music.albumTitle ?? saved.albumTitle
                music.releaseDate = music.releaseDate ?? saved.releaseDate
                music.duration = music.duration ?? saved.duration
                music.trackCount = music.trackCount ?? saved.trackCount
            }
            return music
        }

        /// No link de uma faixa dentro de um álbum, o nome no caminho é o do disco.
        func standalone(_ source: MusicSnapshot) -> MusicSnapshot {
            var music = resolve(source)
            let saved = Key(source).flatMap { references[$0] }
            let path = source.url?.pathComponents ?? []
            if source.kind == .song, path.dropLast(2).last?.lowercased() == "album" {
                let album = music.albumTitle ?? source.title
                music.albumTitle = MusicItemKind.album.displayName + " · " + album
                music.title = "Apple Music"
            } else if source.title == source.kind.displayName {
                music.title = "Apple Music"
            }
            if let title = saved?.title, !title.isEmpty { music.title = title }
            return music
        }
    }
}

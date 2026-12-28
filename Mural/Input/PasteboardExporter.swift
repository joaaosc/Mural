import AppKit
import MuralKit

/// Copia um cartão para a área de transferência: o arquivo guardado, o endereço de um link (com o
/// título do cartão) ou, para notas e listas, o texto (no formato que o próprio mural reconhece ao colar).
enum PasteboardExporter {
    /// Nome da página que acompanha o endereço (`public.url`), como o Safari o grava ao copiar um link.
    private static let urlNameType = NSPasteboard.PasteboardType("public.url-name")

    static func copy(_ item: BoardItem, from model: BoardModel, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        if item.kind == .link, let link = item.link {
            let address = link.url.absoluteString
            let entry = NSPasteboardItem()
            entry.setString(address, forType: .URL)
            entry.setString(item.title, forType: urlNameType)
            entry.setString(address, forType: .string)
            pasteboard.writeObjects([entry])
        } else if item.kind == .appLink, let appLink = item.appLink {
            let exportURL =
                appLink.app == .maps
                ? appLink.sanitizedMapsExportURL(cardTitle: item.title, titleSetByUser: item.titleSetByUser) : appLink.url
            let address = exportURL.absoluteString
            let entry = NSPasteboardItem()
            entry.setString(address, forType: .URL)
            // Lugar sem nome próprio vai sem nome: quem cola leria o genérico como um título escrito pela pessoa.
            if !item.hasUnauthoredMapTitle { entry.setString(item.title, forType: urlNameType) }
            entry.setString(address, forType: .string)
            pasteboard.writeObjects([entry])
        } else if item.kind == .music, let music = item.music {
            if let url = music.url, ExternalURLPolicy.isAppleMusicWebLink(url) {
                let address = url.absoluteString
                let entry = NSPasteboardItem()
                entry.setString(address, forType: .URL)
                entry.setString(item.title, forType: urlNameType)
                entry.setString(address, forType: .string)
                pasteboard.writeObjects([entry])
            } else {
                pasteboard.setString(text(of: music, title: item.title), forType: .string)
            }
        } else if item.kind == .reminder, let reminder = item.reminder {
            pasteboard.setString(text(of: reminder), forType: .string)
        } else if item.kind == .fileReference, let path = item.fileReference?.path {
            // O alvo não é copiado para o mural: o caminho deste Mac é o que identifica o arquivo fora dele.
            pasteboard.setString(path, forType: .string)
        } else if let table = item.table {
            pasteboard.setString(table.tabSeparated(), forType: .string)
        } else if let plot = item.plot {
            pasteboard.setString(plot.expressions.joined(separator: "\n"), forType: .string)
        } else if let url = model.fileURL(for: item) {
            pasteboard.writeObjects([url as NSURL])
        } else if let checklist = item.checklist {
            pasteboard.setString(ChecklistParser.format(checklist), forType: .string)
        } else if item.kind == .text {
            pasteboard.setString(markdown(of: item), forType: .string)
        } else {
            pasteboard.setString(item.displayText, forType: .string)
        }
    }

    /// Apenas o título do cartão de música (sem metadados legados de catálogo).
    static func text(of music: MusicSnapshot, title: String) -> String {
        title
    }

    /// Título do lembrete e, se houver, a data, uma por linha.
    static func text(of reminder: ReminderSnapshot) -> String {
        [reminder.title, reminder.dueDescription()?.text].compactMap { $0 }.joined(separator: "\n")
    }

    /// Nota em Markdown com o título como `#`, no formato que o colar lê de volta.
    static func markdown(of item: BoardItem) -> String {
        let body = item.text ?? ""
        guard !item.title.isEmpty, ItemImporter.leadingHeading(of: body) == nil, !body.hasPrefix(item.title) else { return body }
        return body.isEmpty ? "# \(item.title)" : "# \(item.title)\n\n\(body)"
    }
}

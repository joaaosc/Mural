import AppKit
import Contacts
import Foundation
import UniformTypeIdentifiers

/// Um contato lido de um vCard, com a foto quando ela veio junto.
public struct ContactDraft: Equatable, Sendable {
    public var snapshot: ContactSnapshot
    /// Foto como veio no vCard; o app a reduz e guarda ao criar o cartão (`ContactThumbnailStore`).
    public var thumbnailData: Data?

    public init(snapshot: ContactSnapshot, thumbnailData: Data? = nil) {
        self.snapshot = snapshot
        self.thumbnailData = thumbnailData
    }
}

/// Lê os contatos de um vCard copiado ou arrastado (`public.vcard` ou um arquivo `.vcf`).
///
/// A leitura é só em memória, pelo `CNContactVCardSerialization`: o Buvard nunca consulta o app Contatos (`CNContactStore`) e
/// por isso não pede permissão nem entitlement. O que o vCard não traz fica de fora.
public enum ContactVCardReader {
    public static let vCardType = NSPasteboard.PasteboardType(UTType.vCard.identifier)

    /// Tipos que habilitam Colar quando o vCard vem sozinho.
    public static let pasteTypes: [UTType] = [.vCard]

    /// Máximo de contatos devolvidos por leitura.
    public static let maximumContacts = 200
    /// Maior vCard (em bytes) que se tenta ler.
    public static let maximumBytes = 32 * 1024 * 1024

    /// Os contatos da área de transferência, sem repetir (`ContactSnapshot.dedupeKey`), na ordem da primeira ocorrência.
    /// Lê o dado `public.vcard` de cada item e os arquivos `.vcf` copiados.
    ///
    /// Arquivos só valem como contatos quando TODOS os arquivos copiados são vCards; com qualquer outro arquivo junto (uma
    /// imagem, por exemplo), não há contatos e a importação comum de arquivos cuida da seleção inteira.
    public static func drafts(from pasteboard: NSPasteboard) -> [ContactDraft] {
        var found: [ContactDraft] = []
        for item in pasteboard.pasteboardItems ?? [] {
            if let data = item.data(forType: vCardType) { found += drafts(fromVCard: data) }
            if found.count >= maximumContacts { break }
        }
        if found.isEmpty {
            let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
            let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
            if !urls.isEmpty, urls.allSatisfy(isVCardFile) { found = drafts(fromFiles: urls) }
        }
        return unique(found)
    }

    /// Os contatos de arquivos de vCard (o painel de arquivos), sem repetir, na ordem da primeira ocorrência. Arquivo vazio, maior
    /// que 32 MB ou que não seja um vCard legível é ignorado. Lê o disco: chamar fora do ator principal.
    public static func drafts(fromFiles urls: [URL]) -> [ContactDraft] {
        var found: [ContactDraft] = []
        for url in urls {
            if let data = fileData(at: url) { found += drafts(fromVCard: data) }
            if found.count >= maximumContacts { break }
        }
        return unique(found)
    }

    /// Os contatos de um vCard (um ou vários); vazio se o dado não é um vCard legível ou passa de 32 MB.
    public static func drafts(fromVCard data: Data) -> [ContactDraft] {
        guard !data.isEmpty, data.count <= maximumBytes,
            let contacts = try? CNContactVCardSerialization.contacts(with: data)
        else { return [] }
        return unique(contacts.prefix(maximumContacts).map(draft(from:)))
    }

    /// Telefones e e-mails guardados por contato.
    public static let maximumValues = 50
    /// Caracteres de cada texto guardado (nome, organização, valor e etiqueta): o mesmo teto que a validação do pacote usa, para o
    /// cartão nunca ser recusado ao exportar nem passar do limite de um campo do iCloud.
    public static let maximumCharacters = 1_000

    /// O contato como o Buvard o guarda. Nome e sobrenome ficam separados; as etiquetas saem localizadas. Os limites
    /// (`maximumValues`, `maximumCharacters`) valem já aqui, na leitura.
    public static func draft(from contact: CNContact) -> ContactDraft {
        let organization = clipped(contact.organizationName)
        let snapshot = ContactSnapshot(
            givenName: clipped(contact.givenName),
            familyName: clipped(contact.familyName),
            organization: organization.isEmpty ? nil : organization,
            phones: contact.phoneNumbers.prefix(maximumValues).map {
                LabeledValue(label: label(of: $0.label), value: clipped($0.value.stringValue))
            },
            emails: contact.emailAddresses.prefix(maximumValues).map {
                LabeledValue(label: label(of: $0.label), value: clipped($0.value as String))
            })
        let thumbnail = contact.isKeyAvailable(CNContactImageDataKey) ? contact.imageData : nil
        return ContactDraft(snapshot: snapshot, thumbnailData: thumbnail)
    }

    // MARK: Interno

    private static func label(of raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let localized = CNLabeledValue<NSString>.localizedString(forLabel: raw)
        return localized.isEmpty ? nil : clipped(localized)
    }

    private static func clipped(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumCharacters))
    }

    private static func isVCardFile(_ url: URL) -> Bool {
        url.isFileURL && ["vcf", "vcard"].contains(url.pathExtension.lowercased())
    }

    private static func fileData(at url: URL) -> Data? {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, size <= maximumBytes else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func unique(_ drafts: [ContactDraft]) -> [ContactDraft] {
        var seen = Set<String>()
        return drafts.filter { seen.insert($0.snapshot.dedupeKey).inserted }.prefix(maximumContacts).map { $0 }
    }
}

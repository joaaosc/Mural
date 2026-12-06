import Foundation

/// Um arquivo ou uma pasta do Mac que o cartão aponta sem copiar: o nome, o tamanho e o tipo ficam guardados para o cartão aparecer
/// mesmo quando o alvo não está ao alcance.
///
/// O marcador de acesso (`bookmark`), o caminho e o estado "não encontrado" são de cada Mac: o marcador com escopo de segurança só
/// devolve o acesso no Mac (e no app) que o criou, e o caminho de um Mac não diz nada em outro. Por isso ficam fora do iCloud e do
/// pacote exportado (`SharedFieldPolicy.shared`, `BoardImportNormalizer`).
public struct FileReferenceInfo: Codable, Hashable, Sendable {
    /// Nome do arquivo como o Finder o mostra.
    public var displayName: String
    /// Tamanho em bytes; `nil` para pasta (ou quando não foi possível ler).
    public var byteCount: Int64?
    /// Identificador do tipo uniforme (`UTType.identifier`), como `public.zip-archive`.
    public var typeIdentifier: String?
    public var isDirectory: Bool
    /// Marcador de acesso com escopo de segurança, criado quando a pessoa escolheu o arquivo. Parte local de cada Mac.
    public var bookmark: Data?
    /// Caminho do alvo neste Mac, só para mostrar e para a busca. Parte local de cada Mac.
    public var path: String?
    /// `true` quando o alvo não foi encontrado neste Mac. Parte local de cada Mac.
    public var isMissing: Bool

    public init(
        displayName: String,
        byteCount: Int64? = nil,
        typeIdentifier: String? = nil,
        isDirectory: Bool = false,
        bookmark: Data? = nil,
        path: String? = nil,
        isMissing: Bool = false
    ) {
        self.displayName = displayName
        self.byteCount = byteCount
        self.typeIdentifier = typeIdentifier
        self.isDirectory = isDirectory
        self.bookmark = bookmark
        self.path = path
        self.isMissing = isMissing
    }

    private enum CodingKeys: String, CodingKey {
        case displayName, byteCount, typeIdentifier, isDirectory, bookmark, path, isMissing
    }

    /// Só o nome é obrigatório ao ler, para o formato poder ganhar campos sem invalidar murais já gravados.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displayName = try container.decode(String.self, forKey: .displayName)
        // Valores absurdos num arquivo adulterado viram "desconhecido" em vez de derrubar o cartão.
        byteCount = (try container.decodeIfPresent(Int64.self, forKey: .byteCount)).flatMap { $0 >= 0 ? $0 : nil }
        typeIdentifier = (try container.decodeIfPresent(String.self, forKey: .typeIdentifier)).flatMap {
            $0.contains(".") && $0.count <= 1_000 ? $0 : nil
        }
        isDirectory = try container.decodeIfPresent(Bool.self, forKey: .isDirectory) ?? false
        bookmark = try container.decodeIfPresent(Data.self, forKey: .bookmark)
        path = (try container.decodeIfPresent(String.self, forKey: .path)).flatMap {
            $0.split(separator: "/", omittingEmptySubsequences: false).contains("..") ? nil : $0
        }
        isMissing = try container.decodeIfPresent(Bool.self, forKey: .isMissing) ?? false
    }

    /// Sem chaves vazias: o que falta e o `false` ficam de fora do JSON.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(displayName, forKey: .displayName)
        try container.encodeIfPresent(byteCount, forKey: .byteCount)
        try container.encodeIfPresent(typeIdentifier, forKey: .typeIdentifier)
        if isDirectory { try container.encode(true, forKey: .isDirectory) }
        try container.encodeIfPresent(bookmark, forKey: .bookmark)
        try container.encodeIfPresent(path, forKey: .path)
        if isMissing { try container.encode(true, forKey: .isMissing) }
    }

    /// Chave para reconhecer o mesmo alvo vindo de outro Mac: nome, tamanho e tipo, que viajam; o marcador e o caminho não viajam.
    public var dedupeKey: String {
        "\(displayName)|\(byteCount ?? -1)|\(typeIdentifier ?? "")"
    }

    /// "Pasta" ou "Arquivo", o tamanho e o aviso de não encontrado, na ordem em que a voz os lê; o nome fica por conta do rótulo.
    public var spokenDetails: [String] {
        var parts = [
            isDirectory
                ? String(
                    localized: "Pasta", bundle: #bundle, comment: "Lido em voz alta (VoiceOver): o cartão aponta para uma pasta do Mac.")
                : String(
                    localized: "Arquivo", bundle: #bundle, comment: "Lido em voz alta (VoiceOver): o cartão aponta para um arquivo do Mac.")
        ]
        if !isDirectory, let byteCount { parts.append(ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)) }
        if isMissing {
            parts.append(
                String(
                    localized: "não encontrado", bundle: #bundle,
                    comment: "Lido em voz alta (VoiceOver) quando o arquivo ou a pasta de um cartão não existe mais."))
        }
        return parts
    }
}

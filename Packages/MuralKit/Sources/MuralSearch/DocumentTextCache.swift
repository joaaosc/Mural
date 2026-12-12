import Foundation

/// Guarda em disco o texto já extraído de cada documento, para o app não reler um PDF de 800 páginas a cada abertura.
///
/// Um arquivo de cache por documento, em `directory` (o app aponta para dentro de `Caches/`: o sistema pode apagá-lo a
/// qualquer hora, e nada do conteúdo dos documentos sai de lá). A chave é o nome do arquivo em `Items/` mais o tamanho e a
/// data de modificação (`Stamp`): arquivo mudado = cache velho = refaz. Leitura tolerante: cache ilegível, de outra versão,
/// grande demais ou de outro arquivo conta como ausente, nunca como erro.
public struct DocumentTextCache: Sendable {
    /// Sobe quando a forma de `DocumentText` ou os tetos da extração mudam; cache de versão antiga é ignorado e apagado na poda.
    /// A 2 veio com a correção que parou de marcar como completo o texto cortado pelo tempo: os arquivos da 1 podem ter texto
    /// cortado e valer como inteiro.
    public static let formatVersion = 2
    /// Cache maior que isto não é lido: o teto da extração (3 MiB de texto) cabe com folga no JSON, e um arquivo maior é lixo.
    static let maxFileBytes = 16 * 1024 * 1024

    /// A identidade de uma versão do arquivo: tamanho e data de modificação (em milissegundos).
    public struct Stamp: Codable, Equatable, Sendable {
        public var size: Int
        public var modified: Int64
    }

    private struct Envelope: Codable {
        var version: Int
        var fileName: String
        var stamp: Stamp
        var text: DocumentText
    }

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// O carimbo do arquivo agora, ou `nil` se ele não existe. Lê com `attributesOfItem`: `URL.resourceValues` guarda o valor
    /// na própria `URL` e devolveria o tamanho e a data de antes de o arquivo mudar.
    public static func stamp(of url: URL) -> Stamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            let size = attributes[.size] as? Int, let date = attributes[.modificationDate] as? Date
        else { return nil }
        return Stamp(size: size, modified: Int64((date.timeIntervalSince1970 * 1000).rounded()))
    }

    public func load(fileName: String, stamp: Stamp) -> DocumentText? {
        guard let url = cacheURL(for: fileName),
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size <= Self.maxFileBytes,
            let data = try? Data(contentsOf: url), let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
            envelope.version == Self.formatVersion, envelope.fileName == fileName, envelope.stamp == stamp
        else { return nil }
        return envelope.text
    }

    /// Falha de gravação (disco cheio, pasta sumida) é ignorada: o texto continua no índice, só não sobrevive ao app.
    public func store(_ text: DocumentText, fileName: String, stamp: Stamp) {
        guard let url = cacheURL(for: fileName) else { return }
        let envelope = Envelope(version: Self.formatVersion, fileName: fileName, stamp: stamp, text: text)
        guard let data = try? JSONEncoder().encode(envelope) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Apaga o cache de quem não está em `fileNames` (documento removido do mural) e todo o cache de versão antiga, de quem
    /// estiver vivo ou não: a versão mora na extensão do arquivo, então não é preciso abrir cada um para saber. Só chame com a
    /// lista COMPLETA dos arquivos vivos: uma lista curta apagaria cache bom (que seria refeito, mas é trabalho perdido).
    public func prune(keeping fileNames: Set<String>) {
        let keep = Set(fileNames.compactMap { cacheURL(for: $0)?.lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension.hasPrefix(Self.fileExtensionPrefix) && !keep.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static let fileExtensionPrefix = "textcache"
    /// `textcache2`, `textcache3`…: a extensão carrega a versão (a 1 gravava só `textcache`).
    static let fileExtension = fileExtensionPrefix + String(formatVersion)

    /// Só nomes simples: o nome vem do `board.json`, que pode ter vindo de fora, e não pode sair de `directory`.
    private func cacheURL(for fileName: String) -> URL? {
        guard Self.isPlainFileName(fileName), fileName.utf8.count + Self.fileExtension.utf8.count + 1 <= 255 else { return nil }
        return directory.appendingPathComponent(fileName + "." + Self.fileExtension, isDirectory: false)
    }

    /// Um nome de arquivo sem pasta: sem barra, sem `..`, sem nulo e sem começar por ponto.
    public static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 255 && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
            && !name.contains(":")
    }
}

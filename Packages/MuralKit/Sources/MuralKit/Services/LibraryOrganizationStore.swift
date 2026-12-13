import Foundation

/// Guarda o `LibraryOrganization` em `Organization.json`, na raiz da biblioteca. A leitura é tolerante: um índice de
/// favoritos e pastas nunca pode impedir o app de abrir os murais.
public actor LibraryOrganizationStore {
    public static let fileName = "Organization.json"

    private let fileURL: URL
    private let directory: URL
    /// `true` quando o arquivo é de uma versão futura ou existe mas não pôde ser lido: o store não grava por cima dele.
    public private(set) var isReadOnly = false

    public init(rootDirectory: URL) {
        directory = rootDirectory
        fileURL = rootDirectory.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    /// Arquivo ausente vale como vazio. Ilegível: vazio, e o arquivo quebrado vai para `Organization.corrupt-<uuid>.json`
    /// ao lado, para diagnóstico (se não puder ser movido, vazio e somente leitura). Versão maior que a suportada, ou arquivo
    /// que existe mas não abre (permissão, disco, arquivo só na nuvem): vazio e somente leitura.
    public func load() -> LibraryOrganization {
        isReadOnly = false
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return .empty
        } catch {
            // "Não consegui ler" não é "não existe": gravar o vazio por cima apagaria favoritos e pastas bons.
            isReadOnly = true
            return .empty
        }
        let decoder = JSONDecoder()
        if let header = try? decoder.decode(SchemaHeader.self, from: data) {
            if header.schemaVersion > LibraryOrganization.currentSchemaVersion {
                isReadOnly = true
                return .empty
            }
            if let organization = try? decoder.decode(LibraryOrganization.self, from: data) { return organization }
        }
        let aside = directory.appendingPathComponent("Organization.corrupt-\(UUID().uuidString).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: aside)
        } catch {
            // Não foi posto de lado: a próxima gravação trocaria o único exemplar, que ainda pode ser recuperado à mão.
            isReadOnly = true
        }
        return .empty
    }

    /// Saída do modo somente leitura: o arquivo atual (de versão futura ou que não abre) é GUARDADO ao lado, como
    /// `Organization.unreadable-<data>.json`, nunca apagado, e o store volta a ser gravável. Devolve onde o arquivo foi parar
    /// (`nil` se ele já não existia). Se o arquivo não pôde ser movido, lança e continua somente leitura: gravar por cima
    /// destruiria o único exemplar.
    @discardableResult
    public func startOver(now: Date = Date()) throws -> URL? {
        guard isReadOnly else { return nil }
        do {
            _ = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            // Só o "não existe" libera; qualquer outra falha (pasta ilegível) lança e mantém o somente leitura.
            isReadOnly = false
            return nil
        }
        // Sem ":" (o Finder o mostra como "/"); local e fixo, para o nome não depender do idioma do sistema.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        let stamp = formatter.string(from: now)
        var aside = directory.appendingPathComponent("Organization.unreadable-\(stamp).json")
        // Dois "recomeços" no mesmo segundo não podem se sobrescrever: o guardado é o único exemplar do arquivo.
        var attempt = 2
        while FileManager.default.fileExists(atPath: aside.path) {
            aside = directory.appendingPathComponent("Organization.unreadable-\(stamp)-\(attempt).json")
            attempt += 1
        }
        try FileManager.default.moveItem(at: fileURL, to: aside)
        isReadOnly = false
        return aside
    }

    /// Grava de forma atômica (temporário e troca), com chaves ordenadas: o mesmo valor dá os mesmos bytes. Sem efeito em
    /// modo somente leitura.
    public func save(_ organization: LibraryOrganization) throws {
        guard !isReadOnly else { return }
        guard organization.schemaVersion <= LibraryOrganization.currentSchemaVersion else {
            throw BoardLibraryError.futureSchema(organization.schemaVersion)
        }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let header = try JSONDecoder().decode(SchemaHeader.self, from: Data(contentsOf: fileURL))
            guard header.schemaVersion <= LibraryOrganization.currentSchemaVersion else {
                throw BoardLibraryError.futureSchema(header.schemaVersion)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(organization)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = fileURL.appendingPathExtension("tmp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try data.write(to: temporary, options: .atomic)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: fileURL)
        }
    }
}

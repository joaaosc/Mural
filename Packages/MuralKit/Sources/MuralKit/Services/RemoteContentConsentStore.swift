import Foundation

/// Murais importados de um arquivo `.mural` ou recebidos por convite do iCloud que ainda não têm permissão para buscar prévias
/// de link e capas de música na internet. Fica num JSON local na raiz da biblioteca, fora dos pacotes: não vai na exportação
/// nem no iCloud.
///
/// Entram aqui o mural importado de um arquivo e o de outra pessoa (banco compartilhado), quando o pacote dele nasce neste Mac;
/// o criado no app nunca entra. Os dois contam como "importados" (`isImported`), o que para um compartilhado não muda nada: ele
/// já não é próprio.
public struct RemoteContentConsentStore: Sendable {
    public static let fileName = "RemoteContent.json"

    private struct Stored: Codable {
        var blocked: [BoardID]
        /// Chave nova: arquivos antigos não a têm (`nil`).
        var imported: [BoardID]?
        /// Chave nova: o arquivo anterior não decodificava e foi posto de lado (`isRecovered`).
        var recovered: Bool?
        /// Chave nova: os murais que a pessoa permitiu depois da recuperação.
        var allowed: [BoardID]?
    }

    private let fileURL: URL
    private var blocked: Set<BoardID>
    /// Murais que vieram de um arquivo. Diferente de `blocked`, a permissão não tira daqui: o mural continua não sendo "próprio".
    private var imported: Set<BoardID>
    /// O arquivo existe mas não abriu (erro de leitura, não de conteúdo). Sem saber quais murais vieram de fora, a falha é
    /// fechada: todo mural fica sem buscas (até a pessoa permitir, só nesta sessão) e conta como importado; nada é gravado por
    /// cima, porque o arquivo pode estar bom e só inacessível agora.
    private var isUnreadable = false
    private var allowedWhileUnreadable: Set<BoardID> = []
    /// O arquivo abriu mas não decodificava: foi copiado para `RemoteContent.corrupt-<uuid>.json` e a lista recomeçou fechada
    /// (todo mural fora de `allowed` sem buscas e todo mural contando como importado), mas gravável: a permissão dura.
    private var isRecovered = false
    private var allowed: Set<BoardID> = []

    /// Lê o arquivo de `directory`. Arquivo ausente vale como vazio; que não abre bloqueia na sessão (`isUnreadable`); que não
    /// decodifica é posto de lado e a lista recomeça fechada (`isRecovered`). Nunca lança.
    public init(directory: URL) {
        fileURL = directory.appendingPathComponent(Self.fileName, isDirectory: false)
        blocked = []
        imported = []
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return  // Ninguém importou nada ainda.
        } catch {
            isUnreadable = true
            return
        }
        if let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            blocked = Set(stored.blocked)
            // A versão antiga só registrava os murais recebidos enquanto bloqueados.
            imported = blocked.union(stored.imported ?? [])
            isRecovered = stored.recovered ?? false
            allowed = Set(stored.allowed ?? [])
            return
        }
        // Cópia antes de gravar por cima: se a cópia falha, o arquivo quebrado fica intacto e a sessão segue como ilegível.
        let aside = directory.appendingPathComponent("RemoteContent.corrupt-\(UUID().uuidString).json", isDirectory: false)
        guard (try? FileManager.default.copyItem(at: fileURL, to: aside)) != nil else {
            isUnreadable = true
            return
        }
        // Gravado já: sem a marca no disco, a próxima abertura veria uma lista vazia e liberaria todo mural.
        isRecovered = true
        save()
    }

    public func isBlocked(_ id: BoardID) -> Bool {
        blocked.contains(id) || (isUnreadable && !allowedWhileUnreadable.contains(id)) || (isRecovered && !allowed.contains(id))
    }

    /// O mural veio de um arquivo `.mural`, mesmo depois de a pessoa permitir as buscas.
    public func isImported(_ id: BoardID) -> Bool { imported.contains(id) || isUnreadable || isRecovered }

    /// Marca o mural recém-importado como sem permissão (e como importado).
    public mutating func block(_ id: BoardID) {
        update {
            $0.blocked.insert(id)
            $0.imported.insert(id)
        }
    }

    /// Marca e grava no disco o bloqueio antes de publicar um mural importado. Se o arquivo não puder ser
    /// lido ou gravado, mantém o estado anterior em memória e propaga o erro para cancelar a importação.
    public mutating func blockStrictly(_ id: BoardID) throws {
        guard !isUnreadable else { throw CocoaError(.fileWriteNoPermission) }
        var nextBlocked = blocked
        var nextImported = imported
        var nextAllowed = allowed
        nextBlocked.insert(id)
        nextImported.insert(id)
        nextAllowed.remove(id)
        try persist(blocked: nextBlocked, imported: nextImported, allowed: nextAllowed)
        blocked = nextBlocked
        imported = nextImported
        allowed = nextAllowed
    }

    /// A pessoa permitiu as buscas deste mural; ele segue marcado como importado.
    public mutating func allow(_ id: BoardID) {
        if isUnreadable { allowedWhileUnreadable.insert(id) }
        let recovered = isRecovered
        update {
            $0.blocked.remove(id)
            if recovered { $0.allowed.insert(id) }
        }
    }

    /// O mural foi apagado: some do arquivo.
    public mutating func forget(_ id: BoardID) {
        update {
            $0.blocked.remove(id)
            $0.imported.remove(id)
            $0.allowed.remove(id)
        }
    }

    /// Aplica a mudança e grava só se o conjunto mudou. A falha de gravação não é propagada: no pior caso o
    /// estado volta ao do último arquivo gravado na próxima abertura.
    private mutating func update(
        _ change: (inout (blocked: Set<BoardID>, imported: Set<BoardID>, allowed: Set<BoardID>)) -> Void
    ) {
        var sets = (blocked: blocked, imported: imported, allowed: allowed)
        change(&sets)
        guard sets.blocked != blocked || sets.imported != imported || sets.allowed != allowed else { return }
        (blocked, imported, allowed) = sets
        save()
    }

    private func save() {
        // Gravar por cima de um arquivo que não deu para ler apagaria a lista de murais vindos de fora.
        guard !isUnreadable else { return }
        try? persist(blocked: blocked, imported: imported, allowed: allowed)
    }

    private func persist(blocked: Set<BoardID>, imported: Set<BoardID>, allowed: Set<BoardID>) throws {
        // Ordem estável pelo texto do id, para o arquivo não mudar à toa.
        let sorted = { (ids: Set<BoardID>) in ids.sorted { $0.description < $1.description } }
        // Fora da recuperação as chaves novas nem aparecem: o arquivo fica igual ao de antes.
        let stored = Stored(
            blocked: sorted(blocked), imported: sorted(imported), recovered: isRecovered ? true : nil,
            allowed: isRecovered ? sorted(allowed) : nil)
        let data = try JSONEncoder().encode(stored)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}

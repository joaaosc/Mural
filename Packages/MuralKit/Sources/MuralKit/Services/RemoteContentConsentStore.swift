import Foundation

/// Murais importados de um arquivo `.mural` que ainda não têm permissão para buscar prévias de link e capas de
/// música na internet. Fica num JSON local na raiz da biblioteca, fora dos pacotes: não vai na exportação nem no iCloud.
///
/// Só entra aqui o mural importado de um arquivo; o criado no app e o recebido por convite do iCloud nunca entram.
public struct RemoteContentConsentStore: Sendable {
    public static let fileName = "RemoteContent.json"

    private struct Stored: Codable {
        var blocked: [BoardID]
        /// Chave nova: arquivos antigos não a têm (`nil`).
        var imported: [BoardID]?
    }

    private let fileURL: URL
    private var blocked: Set<BoardID>
    /// Murais que vieram de um arquivo. Diferente de `blocked`, a permissão não tira daqui: o mural continua não sendo "próprio".
    private var imported: Set<BoardID>
    /// O arquivo existe mas não abriu ou não decodificou. Sem saber quais murais vieram de fora, a falha é fechada: todo
    /// mural fica sem buscas (até a pessoa permitir, só nesta sessão) e conta como importado; nada é gravado por cima.
    private var isUnreadable = false
    private var allowedWhileUnreadable: Set<BoardID> = []

    /// Lê o arquivo de `directory`. Arquivo ausente vale como vazio; ilegível bloqueia (ver `isUnreadable`). Nunca lança.
    public init(directory: URL) {
        fileURL = directory.appendingPathComponent(Self.fileName, isDirectory: false)
        blocked = []
        imported = []
        do {
            let stored = try JSONDecoder().decode(Stored.self, from: Data(contentsOf: fileURL))
            blocked = Set(stored.blocked)
            imported = Set(stored.imported ?? [])
        } catch CocoaError.fileReadNoSuchFile {
            // Ninguém importou nada ainda.
        } catch {
            isUnreadable = true
        }
    }

    public func isBlocked(_ id: BoardID) -> Bool {
        blocked.contains(id) || (isUnreadable && !allowedWhileUnreadable.contains(id))
    }

    /// O mural veio de um arquivo `.mural`, mesmo depois de a pessoa permitir as buscas.
    public func isImported(_ id: BoardID) -> Bool { imported.contains(id) || isUnreadable }

    /// Marca o mural recém-importado como sem permissão (e como importado).
    public mutating func block(_ id: BoardID) {
        update {
            $0.blocked.insert(id)
            $0.imported.insert(id)
        }
    }

    /// A pessoa permitiu as buscas deste mural; ele segue marcado como importado.
    public mutating func allow(_ id: BoardID) {
        if isUnreadable { allowedWhileUnreadable.insert(id) }
        update { $0.blocked.remove(id) }
    }

    /// O mural foi apagado: some do arquivo.
    public mutating func forget(_ id: BoardID) {
        update {
            $0.blocked.remove(id)
            $0.imported.remove(id)
        }
    }

    /// Aplica a mudança e grava só se o conjunto mudou. A falha de gravação não é propagada: no pior caso o
    /// estado volta ao do último arquivo gravado na próxima abertura.
    private mutating func update(_ change: (inout (blocked: Set<BoardID>, imported: Set<BoardID>)) -> Void) {
        var sets = (blocked: blocked, imported: imported)
        change(&sets)
        guard sets.blocked != blocked || sets.imported != imported else { return }
        (blocked, imported) = sets
        save()
    }

    private func save() {
        // Gravar por cima de um arquivo que não deu para ler apagaria a lista de murais vindos de fora.
        guard !isUnreadable else { return }
        // Ordem estável pelo texto do id, para o arquivo não mudar à toa.
        let stored = Stored(
            blocked: blocked.sorted { $0.description < $1.description },
            imported: imported.sorted { $0.description < $1.description })
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

import Foundation

/// A caixa de saída do Editor do Buvard na pasta do grupo de apps (`<grupo>/Outbox`), o caminho do texto até o Buvard.
///
/// O auxiliar grava o rascunho em `Outbox/<id>/` (`send(_:)`) e abre `mural://paste?draft=<id>` no Mural que o contém. O Buvard lê o
/// rascunho (`TextEditorDraft.load(from:copyingImagesTo:)`), mostra a galeria "Colar no Mural" e, ao colar, grava `done.json` na
/// mesma pasta (`markDone(_:boardName:)`); se a galeria fecha sem colar, grava `cancelled.json` (`markCancelled(_:)`). O auxiliar vê
/// um dos dois (`outcome(for:)`), diz o que aconteceu e apaga a pasta (`remove(_:)`). O que sobrar (um dos dois saiu antes, a
/// pessoa voltou a escrever no auxiliar) é varrido depois de um dia (`sweep(olderThan:now:)`).
nonisolated public struct EditorOutbox: Sendable {
    /// O grupo de apps do Buvard e do Editor do Buvard, do mesmo time.
    public static let groupIdentifier = "33FPG9442W.com.joaocosta.Mural"
    /// O esquema do endereço que o Buvard registra (`CFBundleURLTypes`).
    public static let urlScheme = "mural"
    /// O nome do recibo do colar.
    public static let receiptFileName = "done.json"
    /// O nome do aviso de que a galeria fechou sem colar.
    public static let cancellationFileName = "cancelled.json"
    /// Quanto um rascunho esquecido fica na pasta antes da varredura.
    public static let maximumAge: TimeInterval = 24 * 60 * 60

    /// O recibo que o Buvard grava depois de colar.
    nonisolated public struct Receipt: Codable, Equatable, Sendable {
        /// O nome do mural que recebeu o texto.
        public var boardName: String
        public var pastedAt: Date

        public init(boardName: String, pastedAt: Date) {
            self.boardName = boardName
            self.pastedAt = pastedAt
        }
    }

    /// O que o Buvard fez com um rascunho.
    nonisolated public enum Outcome: Equatable, Sendable {
        /// Colou, com este recibo.
        case pasted(Receipt)
        /// A galeria fechou sem colar, ou o rascunho não pôde ser lido.
        case cancelled
    }

    /// A pasta `Outbox`.
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// A caixa de saída na pasta do grupo; `nil` quando o sistema não dá a pasta (app sem o grupo nos entitlements).
    public static func shared(fileManager: FileManager = .default) -> EditorOutbox? {
        guard let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier) else { return nil }
        return EditorOutbox(root: container.appending(path: "Outbox", directoryHint: .isDirectory))
    }

    /// A pasta de um rascunho.
    public func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    // MARK: Endereço

    /// `mural://paste?draft=<id>`; `nil` se o sistema não conseguir montar o endereço (quem chama trata como falha do envio).
    public static func pasteURL(for id: UUID) -> URL? {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = "paste"
        components.queryItems = [URLQueryItem(name: "draft", value: id.uuidString)]
        return components.url
    }

    /// O rascunho que o endereço pede; `nil` para qualquer outro endereço (outro esquema, outro pedido, sem `draft` ou com um
    /// valor que não é UUID).
    public static func draftID(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == urlScheme, url.host()?.lowercased() == "paste",
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let value = components.queryItems?.first(where: { $0.name == "draft" })?.value
        else { return nil }
        return UUID(uuidString: value)
    }

    // MARK: Auxiliar

    /// Grava o documento num rascunho novo e devolve o id dele. O conteúdo é tirado do documento aqui, no ator principal; a
    /// gravação roda fora dele (`send(_:)` com `Contents`).
    @MainActor
    public func send(_ document: TextEditorDocument) async throws -> UUID {
        try await send(TextEditorDraft.Contents(document))
    }

    /// Grava o conteúdo num rascunho novo, fora do ator principal, e devolve o id dele. Se algo falha (inclusive os tetos de
    /// `TextEditorDraft`), a pasta pela metade é apagada.
    @concurrent
    public func send(_ contents: TextEditorDraft.Contents) async throws -> UUID {
        let id = UUID()
        let folder = folder(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try TextEditorDraft.write(contents, to: folder)
        } catch {
            remove(id)
            throw error
        }
        return id
    }

    /// O recibo do colar, quando o Buvard já o gravou.
    public func receipt(for id: UUID) -> Receipt? {
        let url = folder(for: id).appending(path: Self.receiptFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Receipt.self, from: data)
    }

    /// O que o Buvard fez com o rascunho; `nil` enquanto ele não disse nada. O recibo do colar vale mais que o cancelamento.
    public func outcome(for id: UUID) -> Outcome? {
        if let receipt = receipt(for: id) { return .pasted(receipt) }
        let cancellation = folder(for: id).appending(path: Self.cancellationFileName)
        return FileManager.default.fileExists(atPath: cancellation.path(percentEncoded: false)) ? .cancelled : nil
    }

    /// Lê o resultado fora do ator chamador, para o polling não bloquear a interface.
    @concurrent
    public func outcomeAsync(for id: UUID) async -> Outcome? {
        outcome(for: id)
    }

    /// Apaga a pasta do rascunho (sem erro se ela já não existe).
    public func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(for: id))
    }

    /// Apaga a pasta fora do ator chamador, para o polling não bloquear a interface.
    @concurrent
    public func removeAsync(_ id: UUID) async {
        remove(id)
    }

    // MARK: Mural

    /// Grava o recibo do colar na pasta do rascunho.
    public func markDone(_ id: UUID, boardName: String, at date: Date = .now) throws {
        let folder = folder(for: id)
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        let data = try JSONEncoder().encode(Receipt(boardName: boardName, pastedAt: date))
        try data.write(to: folder.appending(path: Self.receiptFileName), options: .atomic)
    }

    /// Avisa o auxiliar que a galeria fechou sem colar (ou que o rascunho não pôde ser lido), para ele parar de esperar. Como o
    /// recibo, não recria uma pasta que o auxiliar já apagou.
    public func markCancelled(_ id: UUID, at date: Date = .now) throws {
        let folder = folder(for: id)
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        let data = try JSONEncoder().encode(["cancelledAt": date])
        try data.write(to: folder.appending(path: Self.cancellationFileName), options: .atomic)
    }

    // MARK: Limpeza

    /// Apaga os rascunhos com mais de `maximumAge` (pela data de criação da pasta). Só pastas com nome de UUID: o que mais houver na
    /// caixa não é do editor e fica.
    /// - Returns: quantos rascunhos saíram.
    @discardableResult
    public func sweep(olderThan age: TimeInterval = maximumAge, now: Date = .now) -> Int {
        let keys: [URLResourceKey] = [.creationDateKey, .isDirectoryKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: keys) else { return 0 }
        var removed = 0
        for entry in entries where UUID(uuidString: entry.lastPathComponent) != nil {
            let values = try? entry.resourceValues(forKeys: Set(keys))
            guard values?.isDirectory == true, let created = values?.creationDate, now.timeIntervalSince(created) > age else { continue }
            if (try? FileManager.default.removeItem(at: entry)) != nil { removed += 1 }
        }
        return removed
    }
}

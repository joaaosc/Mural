import Foundation

/// Limits used while validating a portable `.mural` package.
public struct BoardPackageLimits: Sendable, Equatable {
    public static let defaultManifestBytes: UInt64 = 1 * 1024 * 1024
    public static let defaultBoardBytes: UInt64 = 64 * 1024 * 1024
    public static let defaultMaximumItems = 10_000
    public static let defaultMaximumFileBytes: UInt64 = 20 * 1024 * 1024 * 1024

    public var manifestBytes: UInt64
    public var boardBytes: UInt64
    public var maximumItems: Int
    public var maximumFileBytes: UInt64
    public var maximumPackageBytes: UInt64

    public init(
        manifestBytes: UInt64 = Self.defaultManifestBytes,
        boardBytes: UInt64 = Self.defaultBoardBytes,
        maximumItems: Int = Self.defaultMaximumItems,
        maximumFileBytes: UInt64 = Self.defaultMaximumFileBytes,
        maximumPackageBytes: UInt64? = nil,
        availableCapacity: UInt64? = nil
    ) {
        self.manifestBytes = manifestBytes
        self.boardBytes = boardBytes
        self.maximumItems = maximumItems
        self.maximumFileBytes = maximumFileBytes
        let capacity = availableCapacity.map { min(Self.defaultMaximumFileBytes, Self.eightyPercent(of: $0)) }
        self.maximumPackageBytes = maximumPackageBytes ?? capacity ?? Self.defaultMaximumFileBytes
    }

    static func eightyPercent(of value: UInt64) -> UInt64 {
        (value / 5) * 4 + ((value % 5) * 4) / 5
    }
}

public enum BoardPortablePackageError: Error, Equatable, Sendable {
    case packageNotDirectory(URL)
    case unexpectedEntry(String)
    case symlink(URL)
    case nestedDirectory(URL)
    case fileTooLarge(URL, limit: UInt64)
    case packageTooLarge(limit: UInt64)
    case invalidManifest(String)
    case futureManifestSchema(Int)
    case invalidBoard(String)
    case futureBoardSchema(Int)
    case futureWorkspaceSchema(Int)
    case tooManyItems(limit: Int)
    case tooManyFreeTexts(limit: Int)
    case textTooLarge(UUID)
    case duplicateItemID(UUID)
    case invalidItemParent(UUID)
    case invalidItemPosition(UUID)
    case invalidFileName(UUID)
    case invalidReminder(UUID)
    case invalidMusic(UUID)
    case invalidContact(UUID)
    case invalidFileReference(UUID)
    case invalidAppLink(UUID)
    case invalidTable(UUID)
    case invalidPlot(UUID)
    case missingAsset(String)
    case duplicateAsset(String)
    case unreferencedAsset(String)
    case assetKindMismatch(UUID, expected: ItemKind, actual: ItemKind?)
    case notDescendant(URL)
    case destinationExists(URL)
    case io(String)
}

public enum BoardPortableWorkspaceStatus: Equatable, Sendable {
    case loaded
    case missing
    case corrupted(String)
    case futureSchema(Int)
}

/// Result of importing a package. The route is a newly-created saved board.
public struct BoardImportResult: Equatable, Sendable {
    public let boardID: BoardID
    public let workspaceStatus: BoardPortableWorkspaceStatus

    public init(boardID: BoardID, workspaceStatus: BoardPortableWorkspaceStatus) {
        self.boardID = boardID
        self.workspaceStatus = workspaceStatus
    }

    public var route: BoardRoute {
        .saved(boardID)
    }
}

struct BoardPortablePackageReadResult: Sendable {
    let snapshot: BoardRepositorySnapshot
    let workspaceStatus: BoardWorkspaceLoadStatus
    let workspaceIssues: [WorkspaceValidationIssue]
    let workspaceDiagnostic: Data?
    /// Nomes dos arquivos válidos de `Previews/` (citados por algum cartão e dentro dos limites), em ordem. Vazio sem a pasta.
    let previewNames: [String]

    init(
        snapshot: BoardRepositorySnapshot,
        workspaceStatus: BoardWorkspaceLoadStatus,
        workspaceIssues: [WorkspaceValidationIssue] = [],
        workspaceDiagnostic: Data? = nil,
        previewNames: [String] = []
    ) {
        self.previewNames = previewNames
        self.snapshot = snapshot
        self.workspaceStatus = workspaceStatus
        self.workspaceIssues = workspaceIssues
        self.workspaceDiagnostic = workspaceDiagnostic
    }
}

/// Validates and copies complete portable packages without touching their source.
/// The actor is intentionally independent from the UI and from `@MainActor`.
public actor BoardPortablePackageService {
    public let limits: BoardPackageLimits
    private let fileManager: FileManager
    private let availableCapacity: @Sendable (URL) -> UInt64?

    public init(
        limits: BoardPackageLimits = BoardPackageLimits(),
        fileManager: FileManager = .default,
        availableCapacity: @escaping @Sendable (URL) -> UInt64? = BoardPortablePackageService.defaultAvailableCapacity
    ) {
        self.limits = limits
        self.fileManager = fileManager
        self.availableCapacity = availableCapacity
    }

    func finalize(package: URL, destination: URL, root: URL) throws -> URL {
        let package = package.standardizedFileURL
        let destination = destination.standardizedFileURL
        let root = root.standardizedFileURL
        try ensureDescendant(package, of: root)
        try ensureDescendant(destination, of: root)
        try ensurePathComponents(from: root, to: package)
        try ensurePathComponents(from: root, to: destination)
        try validate(package)
        guard !fileManager.fileExists(atPath: destination.path) else {
            throw BoardPortablePackageError.destinationExists(destination)
        }
        try fileManager.moveItem(at: package, to: destination)
        return destination
    }

    /// Copies a package into `staging`, validates it, and returns its decoded payload.
    /// The caller owns cleanup of the returned staging directory.
    /// A leitura é coordenada: o sistema baixa o que está só no iCloud e espera o pacote ficar inteiro antes de entregá-lo.
    func copyAndRead(from source: URL, to staging: URL) throws -> BoardPortablePackageReadResult {
        let source = source.standardizedFileURL
        let staging = staging.standardizedFileURL
        let packageLimit = effectivePackageLimit(for: staging.deletingLastPathComponent())
        try ensureNotSymlink(source)
        var coordinationError: NSError?
        var outcome: Result<BoardPortablePackageReadResult, any Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: source, options: [.withoutChanges], error: &coordinationError
        ) { coordinated in
            outcome = Result { try copyPreflightedPackage(from: coordinated, to: staging, packageLimit: packageLimit) }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw BoardPortablePackageError.io("coordinated read did not run") }
        return try outcome.get()
    }

    private func copyPreflightedPackage(
        from source: URL, to staging: URL, packageLimit: UInt64
    ) throws -> BoardPortablePackageReadResult {
        try preflight(source, packageLimit: packageLimit)
        guard !fileManager.fileExists(atPath: staging.path) else {
            throw BoardPortablePackageError.destinationExists(staging)
        }
        do {
            try copyTree(source, to: staging, isPackageRoot: true)
            return try read(staging, allowFutureWorkspace: true, packageLimit: packageLimit, forImport: true)
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    public func validate(_ package: URL) throws {
        let package = package.standardizedFileURL
        _ = try read(package, allowFutureWorkspace: false, packageLimit: effectivePackageLimit(for: package))
    }

    /// O mural e os nomes das imagens de link aceitas de um pacote, lidos no lugar e só para desenhar (a miniatura e a prévia do Finder).
    /// As conferências e os consertos são os da importação: o que o app recusaria abrir também não ganha desenho.
    func readForDrawing(_ package: URL) throws -> (board: Board, previewNames: [String]) {
        let package = package.standardizedFileURL
        let result = try read(package, allowFutureWorkspace: true, packageLimit: limits.maximumPackageBytes, forImport: true)
        let itemsURL = package.appendingPathComponent("Items", isDirectory: true)
        return (try BoardImportNormalizer.normalize(result.snapshot.board, itemsURL: itemsURL), result.previewNames)
    }

    func cleanup(_ package: URL, inside root: URL) throws {
        let package = package.standardizedFileURL
        let root = root.standardizedFileURL
        try ensureDescendant(package, of: root)
        try ensurePathComponents(from: root, to: package)
        guard fileManager.fileExists(atPath: package.path) else { return }
        try ensureNotSymlink(package)
        try fileManager.removeItem(at: package)
    }

    /// `forImport` liga as recusas e normalizações que valem só para pacotes vindos de fora; exportação, cópia do iCloud Drive e
    /// backup usam o modo normal, que nunca é mais rígido do que era.
    private func read(
        _ package: URL, allowFutureWorkspace: Bool, packageLimit: UInt64, forImport: Bool = false
    ) throws -> BoardPortablePackageReadResult {
        let structure = try validateStructure(package)
        let manifestURL = structure.manifestURL
        let boardURL = structure.boardURL
        let itemsURL = structure.itemsURL
        try ensureNoSymlinksRecursively(package, isPackageRoot: true)
        try enforcePackageSize(package, limit: packageLimit)
        try ensureRegularFile(manifestURL)
        try ensureRegularFile(boardURL)
        let manifestData = try boundedData(at: manifestURL, limit: limits.manifestBytes)
        let boardData = try boundedData(at: boardURL, limit: limits.boardBytes)
        let manifest: BoardManifest
        do { manifest = try decode(BoardManifest.self, from: manifestData) } catch {
            throw BoardPortablePackageError.invalidManifest(String(describing: error))
        }
        guard manifest.schemaVersion <= BoardManifest.currentSchemaVersion else {
            throw BoardPortablePackageError.futureManifestSchema(manifest.schemaVersion)
        }
        // A versão primeiro: um pacote de uma build mais nova pode ter tipos e campos que esta não conhece.
        if let future = Board.futureFormatVersion(in: boardData) { throw BoardPortablePackageError.futureBoardSchema(future) }
        let board: Board
        do { board = try decode(Board.self, from: boardData) } catch {
            throw BoardPortablePackageError.invalidBoard(String(describing: error))
        }
        guard board.formatVersion <= Board.currentFormatVersion else {
            throw BoardPortablePackageError.futureBoardSchema(board.formatVersion)
        }
        try validateBoard(board, itemsURL: itemsURL, forImport: forImport)
        let previewNames = try validatePreviews(in: package, board: board, forImport: forImport)

        let workspaceURL = package.appendingPathComponent("view-state.json")
        guard fileManager.fileExists(atPath: workspaceURL.path) else {
            let state = BoardWorkspaceState(contentRevision: manifest.contentRevision).canonicalized(for: board)
            return BoardPortablePackageReadResult(
                snapshot: BoardRepositorySnapshot(manifest: manifest, board: board, workspace: state.state), workspaceStatus: .missing,
                workspaceIssues: state.issues, previewNames: previewNames)
        }
        try ensureRegularFile(workspaceURL)
        let rawWorkspaceData = try boundedData(at: workspaceURL, limit: limits.boardBytes)
        if let header = try? decode(SchemaHeader.self, from: rawWorkspaceData),
            header.schemaVersion > BoardWorkspaceState.currentSchemaVersion
        {
            if !allowFutureWorkspace {
                throw BoardPortablePackageError.futureWorkspaceSchema(header.schemaVersion)
            }
            let state = BoardWorkspaceState(contentRevision: manifest.contentRevision).canonicalized(for: board)
            return BoardPortablePackageReadResult(
                snapshot: BoardRepositorySnapshot(manifest: manifest, board: board, workspace: state.state),
                workspaceStatus: .futureSchema(version: header.schemaVersion), workspaceIssues: state.issues,
                workspaceDiagnostic: rawWorkspaceData, previewNames: previewNames)
        }
        let workspace: BoardWorkspaceState
        do {
            workspace = try decode(BoardWorkspaceState.self, from: rawWorkspaceData)
        } catch {
            let state = BoardWorkspaceState(contentRevision: manifest.contentRevision).canonicalized(for: board)
            return BoardPortablePackageReadResult(
                snapshot: BoardRepositorySnapshot(manifest: manifest, board: board, workspace: state.state),
                workspaceStatus: .quarantined(filename: workspaceURL.lastPathComponent), workspaceIssues: state.issues,
                workspaceDiagnostic: rawWorkspaceData, previewNames: previewNames)
        }
        var canonical = workspace.canonicalized(for: board)
        if canonical.state.contentRevision != manifest.contentRevision {
            var state = canonical.state
            state.contentRevision = manifest.contentRevision
            canonical = WorkspaceValidationResult(state: state, issues: canonical.issues + [.contentRevisionAdjusted])
        }
        return BoardPortablePackageReadResult(
            snapshot: BoardRepositorySnapshot(manifest: manifest, board: board, workspace: canonical.state), workspaceStatus: .loaded,
            workspaceIssues: canonical.issues, previewNames: previewNames)
    }

    /// Confere `Previews/`, a pasta das imagens de prévia de link e de capa de música de uma cópia para outras pessoas. Cada
    /// arquivo precisa ter nome seguro, ser comum, caber em `LinkPreviewFiles.maximumEmbeddedBytes`, ser uma imagem legível dentro
    /// do limite de pixels e ser citado por algum cartão. Na exportação, qualquer falha recusa o pacote (a própria exportação só
    /// grava o que passa); na importação, o arquivo que não passa é ignorado e o cartão busca de novo quando a pessoa permitir.
    /// Devolve os nomes aceitos.
    private func validatePreviews(in package: URL, board: Board, forImport: Bool) throws -> [String] {
        let directory = package.appendingPathComponent("Previews", isDirectory: true)
        switch try entryKind(directory) {
        case .missing: return []
        case .directory: break
        case .symlink: throw BoardPortablePackageError.symlink(directory)
        case .regular, .other:
            if forImport { return [] }
            throw BoardPortablePackageError.unexpectedEntry("Previews")
        }
        var cited = Set<String>()
        for item in board.items {
            cited.formUnion([item.link?.previewImageFile, item.link?.iconFile, item.music?.artworkFile].compactMap { $0 })
        }
        var accepted: [String] = []
        for entry in try safeChildren(of: directory).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = entry.lastPathComponent
            let problem: BoardPortablePackageError?
            if try entryKind(entry) != .regular {
                problem = .unexpectedEntry("Previews/\(name)")
            } else if !LinkPreviewFiles.isSafeFileName(name) {
                problem = .unexpectedEntry("Previews/\(name)")
            } else if !cited.contains(name) {
                problem = .unreferencedAsset("Previews/\(name)")
            } else if try fileSize(entry) > UInt64(LinkPreviewFiles.maximumEmbeddedBytes) {
                problem = .fileTooLarge(entry, limit: UInt64(LinkPreviewFiles.maximumEmbeddedBytes))
            } else if !LinkPreviewFiles.isEmbeddable(at: entry) {
                problem = .unexpectedEntry("Previews/\(name)")
            } else {
                problem = nil
            }
            if let problem {
                if forImport { continue }
                throw problem
            }
            accepted.append(name)
        }
        return accepted
    }

    private func validateStructure(_ package: URL) throws -> (manifestURL: URL, boardURL: URL, itemsURL: URL) {
        guard try entryKind(package) == .directory else {
            try ensureNotSymlink(package)
            throw BoardPortablePackageError.packageNotDirectory(package)
        }
        let allowed = Set(["manifest.json", "board.json", "view-state.json", "Items", "Previews"])
        for entry in try safeChildren(of: package, isPackageRoot: true) where !allowed.contains(entry.lastPathComponent) {
            throw BoardPortablePackageError.unexpectedEntry(entry.lastPathComponent)
        }
        let manifestURL = package.appendingPathComponent("manifest.json")
        let boardURL = package.appendingPathComponent("board.json")
        let itemsURL = package.appendingPathComponent("Items", isDirectory: true)
        // Quem recebe o erro mostra o nome do item que falta (a mensagem diz que o pacote está incompleto).
        for required in [manifestURL, boardURL, itemsURL] {
            if try entryKind(required) == .missing { throw BoardPortablePackageError.unexpectedEntry(required.lastPathComponent) }
        }
        guard try entryKind(itemsURL) == .directory else {
            try ensureNotSymlink(itemsURL)
            throw BoardPortablePackageError.unexpectedEntry("Items")
        }
        return (manifestURL, boardURL, itemsURL)
    }

    /// Triagem barata antes de copiar: estrutura, atalhos, tamanho, decodificação, versões e contagens. A conferência completa
    /// (mídia, anexos e imagens) roda uma vez só, sobre a cópia.
    private func preflight(_ package: URL, packageLimit: UInt64) throws {
        let structure = try validateStructure(package)
        try ensureNoSymlinksRecursively(package, isPackageRoot: true)
        try enforcePackageSize(package, limit: packageLimit)
        let manifestData = try boundedData(at: structure.manifestURL, limit: limits.manifestBytes)
        let boardData = try boundedData(at: structure.boardURL, limit: limits.boardBytes)
        let manifest: BoardManifest
        do { manifest = try decode(BoardManifest.self, from: manifestData) } catch {
            throw BoardPortablePackageError.invalidManifest(String(describing: error))
        }
        guard manifest.schemaVersion <= BoardManifest.currentSchemaVersion else {
            throw BoardPortablePackageError.futureManifestSchema(manifest.schemaVersion)
        }
        // A versão primeiro: um pacote de uma build mais nova pode ter tipos e campos que esta não conhece.
        if let future = Board.futureFormatVersion(in: boardData) { throw BoardPortablePackageError.futureBoardSchema(future) }
        let board: Board
        do { board = try decode(Board.self, from: boardData) } catch {
            throw BoardPortablePackageError.invalidBoard(String(describing: error))
        }
        guard board.formatVersion <= Board.currentFormatVersion else {
            throw BoardPortablePackageError.futureBoardSchema(board.formatVersion)
        }
        guard board.items.count <= limits.maximumItems else { throw BoardPortablePackageError.tooManyItems(limit: limits.maximumItems) }
        guard board.freeTexts.count <= BoardImportNormalizer.maximumFreeTexts else {
            throw BoardPortablePackageError.tooManyFreeTexts(limit: BoardImportNormalizer.maximumFreeTexts)
        }
        let workspaceURL = package.appendingPathComponent("view-state.json")
        if try entryKind(workspaceURL) != .missing {
            try ensureRegularFile(workspaceURL)
            _ = try boundedData(at: workspaceURL, limit: limits.boardBytes)
        }
    }

    /// Em `forImport`, nomes citados pelo mural que começam com "." são inválidos (como já são para o mural interno) e as
    /// dimensões dos anexos não são conferidas aqui, porque a normalização as relê do arquivo.
    ///
    /// A tinta (`Board.ink`) não é conferida aqui: o conteúdo de um traço (vazio, fora da faixa, com pontos ou traços demais,
    /// com id repetido) não recusa o pacote, e a importação o conserta (`BoardImportNormalizer`). O pacote com tinta só é
    /// recusado antes, se o `board.json` não decodifica ou passa do tamanho máximo.
    func validateBoard(_ board: Board, itemsURL: URL, forImport: Bool = false) throws {
        guard board.items.count <= limits.maximumItems else { throw BoardPortablePackageError.tooManyItems(limit: limits.maximumItems) }
        var itemsByID: [UUID: BoardItem] = [:]
        for item in board.items {
            guard itemsByID.updateValue(item, forKey: item.id) == nil else {
                throw BoardPortablePackageError.duplicateItemID(item.id)
            }
            guard item.position.x.isFinite, item.position.y.isFinite else { throw BoardPortablePackageError.invalidItemPosition(item.id) }
            if let place = item.folderPosition {
                guard place.x.isFinite, place.y.isFinite else { throw BoardPortablePackageError.invalidItemPosition(item.id) }
            }
        }
        var referenced = Set<String>()
        for item in board.items {
            if item.attachments != nil, item.kind != .text { throw BoardPortablePackageError.invalidFileName(item.id) }
            if item.parentID != nil {
                guard Board.hasValidParentChain(item, in: itemsByID) else {
                    throw BoardPortablePackageError.invalidItemParent(item.id)
                }
            } else if item.kind == .folder, item.fileName != nil {
                throw BoardPortablePackageError.invalidFileName(item.id)
            }
            try validateReminder(of: item)
            try validateMusic(of: item, forImport: forImport)
            try validateLink(of: item)
            try validateContact(of: item, forImport: forImport)
            try validateFileReference(of: item)
            try validateAppLink(of: item)
            try validateTable(of: item)
            try validatePlot(of: item)
            if item.kind.storesFile {
                guard let fileName = item.fileName else {
                    throw BoardPortablePackageError.missingAsset("\(item.id.uuidString):fileName")
                }
                guard isSafeFileName(fileName, forImport: forImport) else { throw BoardPortablePackageError.invalidFileName(item.id) }
                guard referenced.insert(fileName).inserted else { throw BoardPortablePackageError.duplicateAsset(fileName) }
                let asset = itemsURL.appendingPathComponent(fileName)
                try ensureDescendant(asset, of: itemsURL)
                try ensureAssetExists(asset, named: fileName)
                try ensureRegularFile(asset)
                let actualKind = ContentClassifier.kind(forFileAt: asset)
                guard actualKind == item.kind else {
                    throw BoardPortablePackageError.assetKindMismatch(item.id, expected: item.kind, actual: actualKind)
                }
                let size = try fileSize(asset)
                guard size <= limits.maximumFileBytes else {
                    throw BoardPortablePackageError.fileTooLarge(asset, limit: limits.maximumFileBytes)
                }
            } else if item.fileName != nil {
                throw BoardPortablePackageError.invalidFileName(item.id)
            }
        }
        let mediaNames = referenced
        for item in board.items {
            var attachmentNames = Set<String>()
            for attachment in item.attachments ?? [] {
                // Dois anexos com o mesmo nome na mesma nota não fazem sentido: a nota cita um nome só.
                guard attachmentNames.insert(attachment.fileName).inserted else {
                    throw BoardPortablePackageError.invalidFileName(item.id)
                }
                try validateAttachment(attachment, of: item, mediaNames: mediaNames, itemsURL: itemsURL, forImport: forImport)
                if !attachment.isCard { referenced.insert(attachment.fileName) }
            }
        }
        // Nomes que o texto da nota cita e existem em `Items/` também são referenciados.
        for item in board.items where item.kind == .text {
            for name in item.assetFileNames where isSafeFileName(name, forImport: forImport) {
                if try entryKind(itemsURL.appendingPathComponent(name)) != .missing { referenced.insert(name) }
            }
        }
        for asset in try safeChildren(of: itemsURL) {
            guard try entryKind(asset) != .directory else {
                throw BoardPortablePackageError.nestedDirectory(asset)
            }
            guard referenced.contains(asset.lastPathComponent) else {
                throw BoardPortablePackageError.unreferencedAsset(asset.lastPathComponent)
            }
        }
    }

    /// Cartão de lembrete leva o estado do lembrete e nenhum arquivo; os textos têm tamanho razoável.
    private func validateReminder(of item: BoardItem) throws {
        guard item.kind == .reminder else {
            if item.reminder != nil { throw BoardPortablePackageError.invalidReminder(item.id) }
            return
        }
        guard let reminder = item.reminder, item.fileName == nil,
            item.title.count <= 1_000, reminder.title.count <= 1_000, (reminder.notes?.count ?? 0) <= 100_000
        else { throw BoardPortablePackageError.invalidReminder(item.id) }
    }

    /// Um cartão de música guarda só o estado, sem arquivo de mídia; a capa não viaja no pacote.
    private func validateMusic(of item: BoardItem, forImport: Bool) throws {
        guard item.kind == .music else {
            if item.music != nil { throw BoardPortablePackageError.invalidMusic(item.id) }
            return
        }
        guard let music = item.music, item.fileName == nil,
            item.title.count <= 1_000, music.title.count <= 1_000,
            (music.subtitle?.count ?? 0) <= 1_000, (music.albumTitle?.count ?? 0) <= 1_000,
            (music.libraryPlaylistName?.count ?? 0) <= 1_000,
            music.artworkFile.map({ isSafeFileName($0, forImport: forImport) }) ?? true,
            // Valores absurdos viriam de um pacote adulterado e travariam a exibição.
            music.duration.map({ $0.isFinite && $0 >= 0 && $0 <= 10_000_000 }) ?? true,
            music.trackCount.map({ (0...100_000).contains($0) }) ?? true
        else { throw BoardPortablePackageError.invalidMusic(item.id) }
    }

    /// Um cartão de contato guarda só o estado, sem arquivo; a foto reduzida não viaja no pacote. Nomes, telefones e e-mails têm
    /// quantidade e tamanho razoáveis.
    private func validateContact(of item: BoardItem, forImport: Bool) throws {
        guard item.kind == .contact else {
            if item.contact != nil { throw BoardPortablePackageError.invalidContact(item.id) }
            return
        }
        guard let contact = item.contact, item.fileName == nil, item.title.count <= 1_000,
            isValid(contact, forImport: forImport)
        else { throw BoardPortablePackageError.invalidContact(item.id) }
    }

    /// Uma referência a arquivo não traz arquivo nenhum no pacote: só o nome, o tamanho e o tipo do alvo. O marcador e o caminho, se
    /// vierem, têm tamanho razoável (a importação os descarta de qualquer jeito).
    private func validateFileReference(of item: BoardItem) throws {
        guard item.kind == .fileReference else {
            if item.fileReference != nil { throw BoardPortablePackageError.invalidFileReference(item.id) }
            return
        }
        guard let reference = item.fileReference, item.fileName == nil, item.title.count <= 1_000,
            reference.displayName.count <= 255, (reference.typeIdentifier?.count ?? 0) <= 1_000,
            (reference.path?.utf8.count ?? 0) <= 4_096, (reference.bookmark?.count ?? 0) <= 64 * 1024,
            (reference.byteCount ?? 0) >= 0
        else { throw BoardPortablePackageError.invalidFileReference(item.id) }
    }

    /// Um cartão de app guarda só o link e o último estado, sem arquivo. O link é de um app reconhecido e do mesmo app que o cartão
    /// diz (um pacote adulterado não troca um link qualquer por "Notas"); os textos têm teto e as coordenadas ficam na faixa da Terra.
    private func validateAppLink(of item: BoardItem) throws {
        guard item.kind == .appLink else {
            if item.appLink != nil { throw BoardPortablePackageError.invalidAppLink(item.id) }
            return
        }
        guard let appLink = item.appLink, item.fileName == nil, item.title.count <= 1_000,
            AppLinkClassifier.classify(appLink.url)?.app == appLink.app,
            appLink.title.count <= 1_000, (appLink.subtitle?.count ?? 0) <= 500,
            appLink.place.map(isValid) ?? true, appLink.event.map(isValid) ?? true,
            appLink.map.map({ appLink.app == .maps && ($0.placeID.map { AppLinkMap.sanitizedPlaceID($0) == $0 } ?? true) }) ?? true
        else { throw BoardPortablePackageError.invalidAppLink(item.id) }
    }

    /// Uma tabela guarda só os dados, sem arquivo, dentro dos tetos com que o app a cria (`TableSnapshot.isValid`).
    private func validateTable(of item: BoardItem) throws {
        guard item.kind == .table else {
            if item.table != nil { throw BoardPortablePackageError.invalidTable(item.id) }
            return
        }
        guard item.table?.isValid == true, item.fileName == nil, item.title.count <= 1_000 else {
            throw BoardPortablePackageError.invalidTable(item.id)
        }
    }

    private func validatePlot(of item: BoardItem) throws {
        guard item.kind == .plot else {
            if item.plot != nil { throw BoardPortablePackageError.invalidPlot(item.id) }
            return
        }
        guard item.plot?.isValid == true, item.fileName == nil, item.title.count <= 1_000 else {
            throw BoardPortablePackageError.invalidPlot(item.id)
        }
    }

    private func validateLink(of item: BoardItem) throws {
        guard (item.kind == .link) == (item.link != nil), item.link?.hasSafeAddressesAndFiles != false else {
            throw BoardPortablePackageError.invalidBoard("Cartão de link com dados inválidos: \(item.id.uuidString)")
        }
    }

    private func isValid(_ place: PlaceInfo) -> Bool {
        place.hasValidCoordinates && (place.name?.count ?? 0) <= 1_000 && (place.address?.count ?? 0) <= 500
    }

    private func isValid(_ event: EventInfo) -> Bool {
        [event.identifier, event.externalIdentifier, event.location, event.calendarTitle, event.calendarColorHex]
            .allSatisfy { ($0?.count ?? 0) <= 1_000 }
    }

    private func isValid(_ contact: ContactSnapshot, forImport: Bool) -> Bool {
        let values = contact.phones + contact.emails
        return contact.givenName.count <= 1_000 && contact.familyName.count <= 1_000 && (contact.organization?.count ?? 0) <= 1_000
            && contact.phones.count <= 50 && contact.emails.count <= 50
            && values.allSatisfy { $0.value.count <= 1_000 && ($0.label?.count ?? 0) <= 1_000 }
            && (contact.thumbnailFile.map { isSafeFileName($0, forImport: forImport) } ?? true)
    }

    /// Um anexo de nota é uma imagem legível, com nome seguro, tamanho positivo e sem colidir com a mídia de um cartão.
    private func validateAttachment(
        _ attachment: NoteAttachment, of item: BoardItem, mediaNames: Set<String>, itemsURL: URL, forImport: Bool
    ) throws {
        let name = attachment.fileName
        if let card = attachment.card {
            try validateEmbeddedCard(
                card, named: name, pixels: (attachment.pixelWidth, attachment.pixelHeight), of: item, forImport: forImport)
            return
        }
        // Na importação as dimensões são relidas do arquivo depois; o que o pacote declara não conta.
        let validSize = forImport || (attachment.pixelWidth > 0 && attachment.pixelHeight > 0)
        guard NoteImageMarkup.isAttachmentName(name), validSize else {
            throw BoardPortablePackageError.invalidFileName(item.id)
        }
        guard !mediaNames.contains(name) else { throw BoardPortablePackageError.duplicateAsset(name) }
        let asset = itemsURL.appendingPathComponent(name)
        try ensureDescendant(asset, of: itemsURL)
        try ensureAssetExists(asset, named: name)
        try ensureRegularFile(asset)
        guard ImageInspector.inspect(asset) != nil else {
            throw BoardPortablePackageError.assetKindMismatch(item.id, expected: .image, actual: nil)
        }
        guard try fileSize(asset) <= limits.maximumFileBytes else {
            throw BoardPortablePackageError.fileTooLarge(asset, limit: limits.maximumFileBytes)
        }
    }

    /// Um cartão embutido não tem arquivo: o nome é `<UUID>.card`, os pixels são 0 (na importação o que o pacote declara não
    /// conta) e o conteúdo passa pelas mesmas conferências dos cartões avulsos (lembrete e música) ou exige endereço `http`/`https`
    /// (link). Um conteúdo inválido de link recusa o pacote com `invalidBoard`.
    private func validateEmbeddedCard(
        _ card: EmbeddedCard, named name: String, pixels: (width: Int, height: Int), of item: BoardItem, forImport: Bool
    ) throws {
        guard NoteImageMarkup.isCardAttachmentName(name), forImport || (pixels.width == 0 && pixels.height == 0) else {
            throw BoardPortablePackageError.invalidFileName(item.id)
        }
        switch card {
        case .reminder(let reminder):
            guard reminder.title.count <= 1_000, (reminder.notes?.count ?? 0) <= 100_000, reminder.listTitle.count <= 1_000 else {
                throw BoardPortablePackageError.invalidReminder(item.id)
            }
        case .music(let music):
            guard !music.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, music.title.count <= 1_000,
                (music.subtitle?.count ?? 0) <= 1_000, (music.albumTitle?.count ?? 0) <= 1_000,
                (music.libraryPlaylistName?.count ?? 0) <= 1_000,
                music.artworkFile.map({ isSafeFileName($0, forImport: forImport) }) ?? true,
                music.duration.map({ $0.isFinite && $0 >= 0 && $0 <= 10_000_000 }) ?? true,
                music.trackCount.map({ (0...100_000).contains($0) }) ?? true
            else { throw BoardPortablePackageError.invalidMusic(item.id) }
        case .contact(let contact):
            guard isValid(contact, forImport: forImport) else { throw BoardPortablePackageError.invalidContact(item.id) }
        case .link(let link):
            guard link.hasSafeAddressesAndFiles else {
                throw BoardPortablePackageError.invalidBoard("Cartão embutido de link com endereço inválido: \(item.id.uuidString)")
            }
            guard (link.pageTitle?.count ?? 0) <= 1_000, (link.siteName?.count ?? 0) <= 1_000, (link.summary?.count ?? 0) <= 100_000
            else {
                throw BoardPortablePackageError.invalidBoard("Cartão embutido de link com texto grande demais: \(item.id.uuidString)")
            }
        }
    }

    /// Falta de arquivo é `missingAsset`; atalho (inclusive quebrado) é recusado como atalho.
    private func ensureAssetExists(_ asset: URL, named name: String) throws {
        switch try entryKind(asset) {
        case .missing: throw BoardPortablePackageError.missingAsset(name)
        case .symlink: throw BoardPortablePackageError.symlink(asset)
        case .directory, .regular, .other: return
        }
    }

    /// Nomes escondidos (`.DS_Store`, `._foto.png`, `Icon\r`) são criados pelo Finder e por volumes exFAT/SMB; `QuickLook` na
    /// raiz é reservado para uma miniatura futura. Nada disso faz parte do pacote: não conta e não é copiado.
    private func isIgnoredEntry(_ name: String, isPackageRoot: Bool) -> Bool {
        name.hasPrefix(".") || name == "Icon\r" || (isPackageRoot && name == "QuickLook")
    }

    private func copyTree(_ source: URL, to destination: URL, isPackageRoot: Bool = false) throws {
        switch try entryKind(source) {
        case .missing:
            throw BoardPortablePackageError.packageNotDirectory(source)
        case .symlink:
            throw BoardPortablePackageError.symlink(source)
        case .directory:
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            for child in try safeChildren(of: source, isPackageRoot: isPackageRoot) {
                try copyTree(child, to: destination.appendingPathComponent(child.lastPathComponent, isDirectory: false))
            }
        case .regular, .other:
            try ensureRegularFile(source)
            try fileManager.copyItem(at: source, to: destination)
        }
    }

    private func safeChildren(of directory: URL, isPackageRoot: Bool = false) throws -> [URL] {
        try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [])
            .filter { !isIgnoredEntry($0.lastPathComponent, isPackageRoot: isPackageRoot) }
    }

    private func ensureNoSymlinksRecursively(_ root: URL, isPackageRoot: Bool = false) throws {
        switch try entryKind(root) {
        case .symlink: throw BoardPortablePackageError.symlink(root)
        case .directory:
            for child in try safeChildren(of: root, isPackageRoot: isPackageRoot) { try ensureNoSymlinksRecursively(child) }
        case .missing, .regular, .other: return
        }
    }

    private func ensureRegularFile(_ url: URL) throws {
        switch try entryKind(url) {
        case .regular: return
        case .symlink: throw BoardPortablePackageError.symlink(url)
        case .missing, .directory, .other: throw BoardPortablePackageError.unexpectedEntry(url.lastPathComponent)
        }
    }

    private func ensureNotSymlink(_ url: URL) throws {
        if try entryKind(url) == .symlink { throw BoardPortablePackageError.symlink(url) }
    }

    private enum EntryKind { case missing, symlink, directory, regular, other }

    /// Classifica a entrada sem seguir atalhos, o que também pega atalho quebrado (que `fileExists` daria como inexistente).
    private func entryKind(_ url: URL) throws -> EntryKind {
        // O `URL` guarda valores em cache; um novo evita ler o estado de antes de uma troca.
        let fresh = URL(fileURLWithPath: url.path)
        do {
            let values = try fresh.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
            if values.isSymbolicLink == true { return .symlink }
            if values.isDirectory == true { return .directory }
            if values.isRegularFile == true { return .regular }
            return .other
        } catch let error as NSError
            where error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code)
        {
            return .missing
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return .missing
        }
    }

    private func ensureDescendant(_ url: URL, of root: URL) throws {
        let child = url.standardizedFileURL.path
        let parent = root.standardizedFileURL.path
        guard child == parent || child.hasPrefix(parent.hasSuffix("/") ? parent : parent + "/") else {
            throw BoardPortablePackageError.notDescendant(url)
        }
    }

    private func ensurePathComponents(from root: URL, to url: URL) throws {
        let rootPath = root.standardizedFileURL.path
        let urlPath = url.standardizedFileURL.path
        guard urlPath == rootPath || urlPath.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/") else {
            throw BoardPortablePackageError.notDescendant(url)
        }
        var current = root.standardizedFileURL
        try ensureNotSymlink(current)
        let relative = String(urlPath.dropFirst(rootPath.count)).split(separator: "/", omittingEmptySubsequences: true)
        for component in relative {
            current.appendPathComponent(String(component))
            try ensureNotSymlink(current)
        }
    }

    private func boundedData(at url: URL, limit: UInt64) throws -> Data {
        let size = try fileSize(url)
        guard size <= limit else { throw BoardPortablePackageError.fileTooLarge(url, limit: limit) }
        return try Data(contentsOf: url)
    }

    private func fileSize(_ url: URL) throws -> UInt64 {
        let attrs = try fileManager.attributesOfItem(atPath: url.path)
        guard let number = attrs[.size] as? NSNumber else { throw BoardPortablePackageError.io("missing file size") }
        return number.uint64Value
    }

    private func enforcePackageSize(_ package: URL, limit: UInt64) throws {
        var total: UInt64 = 0
        var stack = [(url: package, isPackageRoot: true)]
        while let (current, isPackageRoot) = stack.popLast() {
            switch try entryKind(current) {
            case .missing: continue
            case .directory:
                stack.append(contentsOf: try safeChildren(of: current, isPackageRoot: isPackageRoot).map { ($0, false) })
            case .symlink, .regular, .other:
                let size = try fileSize(current)
                guard UInt64.max - total >= size else { throw BoardPortablePackageError.packageTooLarge(limit: limit) }
                total += size
                if total > limit { throw BoardPortablePackageError.packageTooLarge(limit: limit) }
            }
        }
    }

    private func effectivePackageLimit(for package: URL) -> UInt64 {
        let hardLimit = min(BoardPackageLimits.defaultMaximumFileBytes, limits.maximumPackageBytes)
        guard let capacity = availableCapacity(package) else { return hardLimit }
        return min(hardLimit, BoardPackageLimits.eightyPercent(of: capacity))
    }

    /// Na importação o nome citado também não pode começar com ".", igual a `BoardRepository.isSafeAssetName`: um mural que cita
    /// `.x.png` importaria, mas nunca exportaria.
    private func isSafeFileName(_ name: String, forImport: Bool = false) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && !name.contains(":")
            && !name.contains("\0")
            && !(forImport && name.hasPrefix(".")) && URL(fileURLWithPath: name).lastPathComponent == name
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.timeIntervalSinceReferenceDate)
        }
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(value)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            return Date(timeIntervalSinceReferenceDate: try container.decode(Double.self))
        }
        return try decoder.decode(type, from: data)
    }

    public static func defaultAvailableCapacity(_ url: URL) -> UInt64? {
        try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage.map(
            UInt64.init)
    }
}

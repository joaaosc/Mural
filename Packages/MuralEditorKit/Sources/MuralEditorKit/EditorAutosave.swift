import Darwin
import Foundation
import MuralKit
import OSLog
import Observation

/// O rascunho que o Editor do Buvard guarda sozinho, para o texto sobreviver ao fim do app: o auxiliar fecha junto com o Buvard
/// (regra 2.4.5(iii) da App Store) e, ao abrir de novo, o texto volta. Sem isso, o texto só existia na memória e sair o perdia.
///
/// Mora em `Application Support/EditorAutosave/` do contêiner do próprio auxiliar (o Buvard não lê esta pasta: o que vai ao Buvard é
/// o rascunho da caixa de saída, `EditorOutbox`), no formato de `TextEditorDraft` (`draft.json` com as imagens ao lado):
///
///     EditorAutosave/
///         Draft/            o rascunho de agora
///         Restored/         cópias das imagens que voltaram na abertura; o documento aponta para elas
///         Writing-<uuid>/   uma gravação em andamento
///
/// - `scheduleSave(_:)` espera `delay` de sossego antes de gravar: pedidos seguidos viram um só. A foto do documento
///   (`TextEditorDraft.Contents`) é tirada no fim da espera, no ator principal, e a gravação roda fora dele.
/// - Cada gravação monta uma pasta nova inteira e a troca pela anterior de uma vez só: a próxima abertura nunca acha um rascunho
///   pela metade nem imagens que o texto já não cita. As gravações andam uma atrás da outra, para uma velha nunca chegar depois de
///   uma nova. O texto vai (até 16 MiB de `draft.json`): uma imagem que não se lê ou não cabe nos tetos de `TextEditorDraft` fica
///   de fora, não a gravação inteira. Se a gravação falha (disco cheio), o rascunho anterior fica como estava.
/// - Documento vazio apaga o rascunho.
/// - `restore(into:)` lê o rascunho (leitura estrita, com os tetos de `TextEditorDraft`; arquivo estragado vira "sem rascunho", ou
///   só o texto quando o draft.json se lê; cada pasta ruim fica em `Unreadable/` ou `Unreadable-<uuid>/`) e
///   segura as gravações até acabar: um documento ainda vazio, antes de o texto voltar, apagaria o rascunho que ia voltar.
///   Um `scheduleSave` durante a restauração é adiado (e conta como digitação: o texto guardado não volta por cima dela); um
///   `saveNow` só espera a restauração acabar, sem marcar nada, e então grava o documento já com o texto de volta.
///   As imagens voltam copiadas para `Restored/`, porque a próxima gravação troca `Draft/` e levaria as originais embora.
@MainActor @Observable
public final class EditorAutosave {
    /// O nome da pasta, dentro de `Application Support`.
    public static let folderName = "EditorAutosave"
    /// A pausa na digitação que antecede a gravação.
    public static let defaultDelay: Duration = .seconds(1)

    /// O rascunho do auxiliar, na pasta do contêiner dele; `nil` quando o sistema não dá a pasta `Application Support`.
    public static let shared: EditorAutosave? = {
        let manager = FileManager.default
        guard let support = try? manager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        else { return nil }
        return EditorAutosave(root: support.appending(path: folderName, directoryHint: .isDirectory))
    }()

    private static let logger = Logger(subsystem: "com.joaocosta.Mural.Editor", category: "Rascunho")

    let store: Store
    private let delay: Duration
    /// A espera do próximo `scheduleSave` (e a gravação que vem depois dela).
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// A última gravação pedida: a próxima só começa quando ela acaba.
    @ObservationIgnored private var lastWrite: Task<SaveResult, Never>?
    @ObservationIgnored private var restoreTask: Task<TextEditorDraft.Contents?, Never>?
    @ObservationIgnored private var pendingDocument: TextEditorDocument?
    @ObservationIgnored private(set) var isRestoring = false
    /// O `Draft` ilegível ainda precisa ser colocado de lado antes de uma gravação.
    @ObservationIgnored private var protectsDraft = false
    /// Foto do documento recém-restaurado ainda intocado: evita regravar até 128 MB sem edição ao abrir ou sair.
    @ObservationIgnored private var cleanRestored: (text: String, imageKeys: Set<UUID>, embeds: [UUID: EmbeddedCard])?
    /// Quantas gravações acabaram. Para os testes.
    @ObservationIgnored private(set) var writeCount = 0

    /// O que a última gravação guardou: tudo, tudo menos algumas imagens (ilegíveis ou além dos tetos), ou nada (o anterior ficou).
    nonisolated public enum SaveResult: Equatable, Sendable {
        case saved
        case imagesLeftOut(Int)
        case notSaved
    }
    /// O resultado da última gravação que acabou; o Editor mostra o aviso e pergunta ao fechar a partir dele.
    public private(set) var lastSave = SaveResult.saved

    /// - Parameters:
    ///   - root: a pasta do rascunho (criada na primeira gravação).
    ///   - delay: a pausa na digitação antes de gravar; os testes usam uma curta.
    public init(root: URL, delay: Duration = defaultDelay) {
        self.store = Store(root: root)
        self.delay = delay
    }

    // MARK: Gravar

    /// Pede para guardar o documento daqui a `delay`; um pedido novo antes disso ocupa o lugar do anterior. Durante a restauração o
    /// pedido é adiado até ela acabar e conta como digitação: o texto guardado não volta por cima do que a pessoa escreveu.
    public func scheduleSave(_ document: TextEditorDocument) {
        guard !isRestoring else {
            cleanRestored = nil
            pendingDocument = document
            return
        }
        if matchesCleanRestored(document) {
            return
        }
        cleanRestored = nil
        waiting?.cancel()
        waiting = Task { [weak self, delay] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            _ = await self?.write(Snapshot(document))
        }
    }

    /// Guarda o documento agora e só volta quando a gravação acaba, para o encerramento do app esperar por ela. Cancela a espera de
    /// um `scheduleSave` pendente: a foto de agora vale mais. Durante a restauração, o pedido é adiado até ela acabar e NÃO conta
    /// como digitação (quem sai logo depois de abrir não escreveu nada): o texto guardado volta e é ele que se grava.
    @discardableResult
    public func saveNow(_ document: TextEditorDocument) async -> SaveResult {
        waiting?.cancel()
        waiting = nil
        if isRestoring {
            _ = await restoreTask?.value
            // Se houve digitação, a restauração agenda o pedido adiado ao terminar; a gravação imediata o substitui.
            waiting?.cancel()
            waiting = nil
        }
        if matchesCleanRestored(document), lastSave == .saved, !protectsDraft {
            return .saved
        }
        cleanRestored = nil
        return await write(Snapshot(document))
    }

    private func matchesCleanRestored(_ document: TextEditorDocument) -> Bool {
        guard let cleanRestored else { return false }
        return document.text == cleanRestored.text && Set(document.images.keys) == cleanRestored.imageKeys
            && document.embeds == cleanRestored.embeds
    }

    private func write(_ snapshot: Snapshot) async -> SaveResult {
        let previous = lastWrite
        let task = Task { () -> SaveResult in
            _ = await previous?.value
            if self.protectsDraft {
                guard case .contents = snapshot, await self.store.setAsideBadDraft() else {
                    self.lastSave = .notSaved
                    return .notSaved
                }
                self.protectsDraft = false
            }
            let result = await self.store.save(snapshot)
            self.lastSave = result
            self.writeCount += 1
            Self.logger.debug("Gravação \(self.writeCount) do rascunho terminou")
            return result
        }
        lastWrite = task
        return await task.value
    }

    // MARK: Restaurar

    /// Lê o rascunho guardado (`nil` sem rascunho ou com o arquivo estragado, que vai para o log; nunca falha). Com `document`, o
    /// texto volta para ele, mas só se ele ainda está vazio: a pessoa pode ter começado a escrever enquanto o arquivo era lido, e o
    /// que ela escreveu vale mais. As gravações ficam paradas até o texto voltar.
    @discardableResult
    public func restore(into document: TextEditorDocument? = nil) async -> TextEditorDraft.Contents? {
        if let restoreTask { return await restoreTask.value }
        isRestoring = true
        cleanRestored = nil
        waiting?.cancel()
        waiting = nil
        let task = Task { await performRestore(into: document) }
        restoreTask = task
        let contents = await task.value
        restoreTask = nil
        return contents
    }

    private func performRestore(into document: TextEditorDocument?) async -> TextEditorDraft.Contents? {
        defer {
            isRestoring = false
            if let pendingDocument {
                self.pendingDocument = nil
                scheduleSave(pendingDocument)
            }
        }
        _ = await lastWrite?.value
        let loaded = await store.load()
        let contents = loaded.contents
        protectsDraft = loaded.badDraftRemains
        if let contents, let document {
            if document.isEmpty, pendingDocument == nil {
                // Cartões e imagens antes do texto: o campo redesenha os anexos a partir deles quando o texto muda.
                document.embeds = contents.embeds
                document.images = contents.images
                document.text = contents.text
                if loaded.isPersisted {
                    cleanRestored = (text: contents.text, imageKeys: Set(contents.images.keys), embeds: contents.embeds)
                }
            } else {
                Self.logger.notice("O texto guardado não voltou: a pessoa já tinha começado a escrever.")
            }
        }
        return contents
    }

    /// Espera a gravação agendada acabar. Para os testes.
    func waitUntilSettled() async {
        await waiting?.value
        _ = await lastWrite?.value
    }

    // MARK: Arquivos

    /// O que se grava: o documento vazio apaga o rascunho.
    nonisolated enum Snapshot: Sendable {
        case empty
        case contents(TextEditorDraft.Contents)

        @MainActor
        init(_ document: TextEditorDocument) {
            self = document.isEmpty ? .empty : .contents(TextEditorDraft.Contents(document))
        }
    }

    /// O trabalho com os arquivos, fora do ator principal.
    nonisolated struct Store: Sendable {
        private static let logger = Logger(subsystem: "com.joaocosta.Mural.Editor", category: "Rascunho")

        let root: URL

        /// O rascunho de agora.
        var draftFolder: URL { root.appending(path: "Draft", directoryHint: .isDirectory) }
        /// As cópias das imagens que voltaram na abertura.
        var restoredFolder: URL { root.appending(path: "Restored", directoryHint: .isDirectory) }

        @concurrent
        func save(_ snapshot: Snapshot) async -> SaveResult {
            let writing = root.appending(path: "Writing-\(UUID().uuidString)", directoryHint: .isDirectory)
            switch snapshot {
            case .empty:
                do {
                    if FileManager.default.fileExists(atPath: draftFolder.path(percentEncoded: false)) {
                        // Retira a pasta inteira antes de apagar os arquivos para uma falha não desmontar o rascunho ativo.
                        try FileManager.default.moveItem(at: draftFolder, to: writing)
                        try? FileManager.default.removeItem(at: writing)
                    }
                } catch {
                    Self.logger.error("Rascunho antigo não apagado: \(String(describing: error), privacy: .private)")
                    return .notSaved
                }
                // Documento vazio não tem o que perder.
                return .saved
            case .contents(let contents):
                do {
                    try FileManager.default.createDirectory(at: writing, withIntermediateDirectories: true)
                    let draft = try TextEditorDraft.write(
                        contents, to: writing, skippingUnreadableImages: true, reusingFrom: draftFolder)
                    try install(writing)
                    let leftOut = contents.images.count - draft.images.count
                    if leftOut > 0 {
                        Self.logger.notice("Rascunho gravado sem \(leftOut) imagens: ilegíveis ou além dos tetos")
                        return .imagesLeftOut(leftOut)
                    }
                    return .saved
                } catch {
                    try? FileManager.default.removeItem(at: writing)
                    Self.logger.error("Rascunho não gravado: \(String(describing: error), privacy: .private)")
                    return .notSaved
                }
            }
        }

        struct Loaded: Sendable {
            var contents: TextEditorDraft.Contents?
            // Após a recuperação parcial, o conteúdo precisa de nova gravação mesmo quando a quarentena funcionou.
            var isPersisted = false
            var badDraftRemains = false
        }

        @concurrent
        func load() async -> Loaded {
            removeLeftovers()
            guard FileManager.default.fileExists(atPath: draftFolder.path(percentEncoded: false)) else { return Loaded() }
            do {
                return Loaded(
                    contents: try await TextEditorDraft.load(from: draftFolder, copyingImagesTo: restoredFolder),
                    isPersisted: true)
            } catch {
                Self.logger.error("Rascunho guardado não pôde ser lido: \(String(describing: error), privacy: .private)")
                // "Não consegui ler" não é "vazio": volta o que se lê (texto, cartões e cada imagem boa, copiadas antes de a pasta sair
                // do lugar) e a pasta fica de lado, onde a limpeza e o documento vazio não chegam.
                let recovered = try? TextEditorDraft.read(from: draftFolder)
                    .contents(in: draftFolder, copyingImagesTo: restoredFolder, skippingUnreadableImages: true)
                return Loaded(contents: recovered, badDraftRemains: !(await setAsideBadDraft()))
            }
        }

        @concurrent
        func setAsideBadDraft() async -> Bool {
            let manager = FileManager.default
            var aside = root.appending(path: "Unreadable", directoryHint: .isDirectory)
            if manager.fileExists(atPath: aside.path(percentEncoded: false)) {
                aside = root.appending(path: "Unreadable-\(UUID().uuidString)", directoryHint: .isDirectory)
            }
            do {
                try manager.moveItem(at: draftFolder, to: aside)
                return true
            } catch {
                Self.logger.error("Rascunho ilegível não pôde ficar de lado: \(String(describing: error), privacy: .private)")
                return false
            }
        }

        /// A troca atômica mantém o original no mesmo lugar se falhar.
        func install(_ writing: URL) throws {
            let manager = FileManager.default
            let destination = draftFolder.path(percentEncoded: false)
            guard manager.fileExists(atPath: destination) else {
                try manager.moveItem(at: writing, to: draftFolder)
                return
            }
            guard renamex_np(writing.path(percentEncoded: false), destination, UInt32(RENAME_SWAP)) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            try? manager.removeItem(at: writing)
        }

        /// As gravações que um encerramento brusco deixou pela metade e as imagens copiadas na abertura anterior não servem a mais
        /// nada. Só o que o próprio editor cria: o resto da pasta não é dele.
        private func removeLeftovers() {
            let manager = FileManager.default
            let entries = (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            for entry in entries {
                let name = entry.lastPathComponent
                if name == restoredFolder.lastPathComponent || name.hasPrefix("Writing-") { try? manager.removeItem(at: entry) }
            }
        }
    }
}
